{ config, lib, pkgs, topology, ... }:

with lib;

let
  cfg = config.haSan;

  hasNode = cfg.nodeName != "" && hasAttr cfg.nodeName topology.nodes;
  node = if hasNode then topology.nodes.${cfg.nodeName} else {
    role = "unknown";
    hostId = "00000000";
    addresses = {};
    iscsi = {};
  };

  isStorage = hasNode && node.role == "storage";

  clientVlans = topology.network.clientVlans;

  hasService = service: any (v: elem service v.services) clientVlans;
  hasNfs = isStorage && topology.services.nfs.enable && hasService "nfs";
  hasSmb = isStorage && topology.services.samba.enable && hasService "smb";
  hasIscsi = isStorage && hasService "iscsi";

  firstNonNull = list: findFirst (x: x != null) null list;
  findPkg = names: firstNonNull (map (name: attrByPath [ name ] null pkgs) names);

  openIscsiPkg = findPkg [ "openiscsi" "open-iscsi" ];
  targetcliPkg = findPkg [ "targetcli" "targetcli-fb" ];
  pcsPkg = findPkg [ "pcs" ];
  ocfAgentsPkg = findPkg [ "ocf-resource-agents" "resource-agents" ];
  fenceAgentsPkg = findPkg [ "fence-agents" ];
  sanoidPkg = findPkg [ "sanoid" ];
  cockpitZfsPkg = findPkg [ "cockpit-zfs" ];
  smartmontoolsPkg = findPkg [ "smartmontools" ];
  gptfdiskPkg = findPkg [ "gptfdisk" ];
  zfsPkg = findPkg [ "zfs" ];

  basePackages = filter (pkg: pkg != null) [
    openIscsiPkg
    targetcliPkg
    pcsPkg
    ocfAgentsPkg
    fenceAgentsPkg
    sanoidPkg
    cockpitZfsPkg
    smartmontoolsPkg
    gptfdiskPkg
    zfsPkg
    pkgs.bash
    pkgs.coreutils
    pkgs.curl
    pkgs.findutils
    pkgs.gawk
    pkgs.gnugrep
    pkgs.gnused
    pkgs.iproute2
    pkgs.iptables
    pkgs.iputils
    pkgs.kmod
    pkgs.nettools
    pkgs.nftables
    pkgs.procps
    pkgs.shadow
    pkgs.util-linux
  ];

  sshListenAddresses =
    if !hasNode then []
    else unique (
      optional (node.addresses ? management) node.addresses.management
      ++ optionals isStorage (map (v: v.vip) (filter (v: elem "ssh" v.services) clientVlans))
    );

  hostMappings =
    concatMapStringsSep "\n"
      (n: "${topology.nodes.${n.name}.addresses.management} ${n.name}")
      topology.corosync.nodes;

  sshHardening = ''
    ${concatMapStringsSep "\n" (addr: "ListenAddress ${addr}") sshListenAddresses}
    Port ${toString topology.admin.sshPort}
    PermitRootLogin no
    PasswordAuthentication no
    PubkeyAuthentication yes
    AuthorizedKeysFile .ssh/authorized_keys
    MaxAuthTries 3
    LoginGraceTime 30
    AllowUsers ${concatStringsSep " " topology.admin.allowedUsers}
    X11Forwarding no
    AllowTcpForwarding no
    ClientAliveInterval 300
    ClientAliveCountMax 2
    KexAlgorithms curve25519-sha256,curve25519-sha256@libssh.org
    Ciphers chacha20-poly1305@openssh.com,aes256-gcm@openssh.com
    MACs hmac-sha2-512-etm@openssh.com,hmac-sha2-256-etm@openssh.com
  '';

  corosyncConf = ''
    # Managed by NixOS. Converted from the Ansible HA SAN repository.

    totem {
        version: 2
        cluster_name: ${topology.clusterName}
        transport: ${topology.corosync.transport}
        crypto_cipher: ${topology.corosync.cryptoCipher}
        crypto_hash: ${topology.corosync.cryptoHash}
        token: ${toString topology.corosync.token}
        consensus: ${toString topology.corosync.consensus}
        join: ${toString topology.corosync.join}
        max_messages: ${toString topology.corosync.maxMessages}
    }

    nodelist {
    ${concatMapStringsSep "\n" (n:
      let peer = topology.nodes.${n.name};
      in ''
        node {
            ring0_addr: ${peer.addresses.management}
    ${optionalString (peer.addresses ? storage) "        ring1_addr: ${peer.addresses.storage}\n"}            name: ${n.name}
            nodeid: ${toString n.nodeid}
        }
      ''
    ) topology.corosync.nodes}
    }

    quorum {
        provider: corosync_votequorum
        expected_votes: ${toString (length topology.corosync.nodes)}
    }

    logging {
        to_logfile: yes
        logfile: /var/log/corosync/corosync.log
        to_syslog: yes
    }
  '';

  nftablesClientRules =
    concatMapStringsSep "\n"
      (v: ''
        # ${v.name} (VLAN ${toString v.id}): ${concatStringsSep ", " v.services}
        ${optionalString (elem "nfs" v.services) ''
        ip saddr ${v.subnet} tcp dport 2049 accept
        ${optionalString topology.services.nfs.enableV3 ''
        ip saddr ${v.subnet} tcp dport { 20048, 111 } accept
        ip saddr ${v.subnet} udp dport 111 accept
        ''}
        ''}
        ${optionalString (elem "smb" v.services) ''
        ip saddr ${v.subnet} tcp dport 445 accept
        ''}
        ${optionalString (elem "iscsi" v.services) ''
        ip saddr ${v.subnet} tcp dport 3260 accept
        ''}
        ${optionalString (elem "ssh" v.services) ''
        ip saddr ${v.subnet} tcp dport ${toString topology.admin.sshPort} accept
        ''}
      '')
      clientVlans;

  nftablesConf = ''
    #!/usr/sbin/nft -f
    flush ruleset

    table inet filter {
      chain input {
        type filter hook input priority 0; policy drop;

        iif lo accept
        ct state established,related accept
        ip protocol icmp accept

    ${optionalString isStorage ''
        # Storage network. Backend iSCSI from peer only.
        ip saddr ${topology.network.storage.subnet} tcp dport 3260 accept

        # Client VLAN service policy.
    ${nftablesClientRules}
    ''}

        # Management network.
        ip saddr ${topology.network.management.subnet} tcp dport ${toString topology.admin.sshPort} accept
        ip saddr ${topology.network.management.subnet} udp dport 5405 accept
    ${if topology.firewallRateLimitEnabled then ''
        ip saddr ${topology.network.management.subnet} tcp dport 2224 ct state new limit rate 10/minute burst 30 packets accept
        ip saddr ${topology.network.management.subnet} tcp dport 9090 ct state new limit rate 10/minute burst 30 packets accept
    '' else ''
        ip saddr ${topology.network.management.subnet} tcp dport 2224 accept
        ip saddr ${topology.network.management.subnet} tcp dport 9090 accept
    ''}
        ip saddr ${topology.network.management.subnet} tcp dport 9100 accept
        ip saddr ${topology.network.management.subnet} tcp dport 9664 accept

    ${optionalString isStorage ''
        # Corosync ring1.
        ip saddr ${topology.network.storage.subnet} udp dport 5405 accept
    ''}

        log prefix "nft-drop: " counter drop
      }

      chain forward {
        type filter hook forward priority 0; policy drop;
      }

      chain output {
        type filter hook output priority 0; policy accept;
      }
    }
  '';

  networkdFiles =
    if !hasNode then {}
    else {
      "10-mgmt.network" = ''
        [Match]
        Name=${topology.network.management.interface}

        [Network]
        Address=${node.addresses.management}/${toString topology.network.management.prefixLength}

        [Link]
        MTUBytes=${toString topology.network.management.mtu}
      '';
    }
    // optionalAttrs isStorage {
      "20-storage.network" = ''
        [Match]
        Name=${topology.network.storage.interface}

        [Network]
        Address=${node.addresses.storage}/${toString topology.network.storage.prefixLength}

        [Link]
        MTUBytes=${toString topology.network.storage.mtu}
      '';

      "30-client-parent.network" = ''
        [Match]
        Name=${topology.network.clientParent}

        [Network]
        ${concatMapStringsSep "\n" (v: "VLAN=${v.name}-vlan") clientVlans}

        [Link]
        MTUBytes=${toString (foldl' max 1500 (map (v: v.mtu) clientVlans))}
      '';
    }
    // optionalAttrs isStorage (
      listToAttrs (
        flatten (
          map
            (v: [
              (nameValuePair "${toString (40 + v.id)}-${v.name}.netdev" ''
                [NetDev]
                Name=${v.name}-vlan
                Kind=vlan

                [VLAN]
                Id=${toString v.id}
              '')
              (nameValuePair "${toString (50 + v.id)}-${v.name}.network" ''
                [Match]
                Name=${v.name}-vlan

                [Network]
                Address=${node.addresses.clients.${v.name}}/${toString v.prefixLength}

                [Link]
                MTUBytes=${toString v.mtu}
              '')
            ])
            clientVlans
        )
      )
    );

  exportsText =
    concatMapStringsSep "\n"
      (e: "${e.path} ${e.clients}(${e.options})")
      topology.services.nfs.exports;

  createPoolScriptText =
    if !isStorage then ""
    else if cfg.nodeName == "storage-a"
    then builtins.readFile ../scripts/storage-a/create-pool.sh
    else builtins.readFile ../scripts/storage-b/create-pool.sh;

  lioBackendScriptText =
    if !isStorage then ""
    else if cfg.nodeName == "storage-a"
    then builtins.readFile ../scripts/storage-a/lio-backend.sh
    else builtins.readFile ../scripts/storage-b/lio-backend.sh;

  openIscsiLoginScriptText =
    if !isStorage then ""
    else if cfg.nodeName == "storage-a"
    then builtins.readFile ../scripts/storage-a/openiscsi-login.sh
    else builtins.readFile ../scripts/storage-b/openiscsi-login.sh;

  bootstrapClusterScriptText = builtins.readFile ../scripts/common/bootstrap-cluster.sh;
  configureStonithScriptText = builtins.readFile ../scripts/common/configure-stonith.sh;
  configureResourcesScriptText = builtins.readFile ../scripts/common/configure-resources.sh;
  fenceCheckScriptText = builtins.readFile ../scripts/common/fence_check.sh;
  syncClientTargetScriptText = builtins.readFile ../scripts/common/sync-client-target.sh;
  zfsScrubScriptText = builtins.readFile ../scripts/common/zfs-scrub.sh;

  mkBin = name: text:
    pkgs.writeTextFile {
      inherit name text;
      executable = true;
      destination = "/bin/${name}";
    };

  bootstrapClusterPkg = mkBin "ha-san-bootstrap-cluster" bootstrapClusterScriptText;
  configureStonithPkg = mkBin "ha-san-configure-stonith" configureStonithScriptText;
  configureResourcesPkg = mkBin "ha-san-configure-resources" configureResourcesScriptText;
  fenceCheckPkg = mkBin "fence_check" fenceCheckScriptText;
  syncClientTargetPkg = mkBin "ha-san-sync-client-target" syncClientTargetScriptText;
  zfsScrubPkg = mkBin "ha-san-zfs-scrub" zfsScrubScriptText;
  createPoolPkg = if isStorage then mkBin "ha-san-create-pool" createPoolScriptText else null;
  lioBackendPkg = if isStorage then mkBin "ha-san-lio-backend" lioBackendScriptText else null;
  openIscsiLoginPkg = if isStorage then mkBin "ha-san-openiscsi-login" openIscsiLoginScriptText else null;

  scriptPackages = filter (pkg: pkg != null) [
    bootstrapClusterPkg
    configureStonithPkg
    configureResourcesPkg
    fenceCheckPkg
    syncClientTargetPkg
    zfsScrubPkg
    createPoolPkg
    lioBackendPkg
    openIscsiLoginPkg
  ];

  sanoidConf = ''
    ${concatMapStringsSep "\n\n" (ds: ''
      [${ds.name}]
        use_template = ${ds.template}
        recursive = ${if ds.recursive then "yes" else "no"}
    '') topology.zfs.sanoid.datasets}

    ${concatMapStringsSep "\n\n" (name:
      let tmpl = topology.zfs.sanoid.templates.${name};
      in ''
        [template_${name}]
          hourly = ${toString tmpl.hourly}
          daily = ${toString tmpl.daily}
          monthly = ${toString tmpl.monthly}
          yearly = ${toString tmpl.yearly}
          autosnap = ${if tmpl.autosnap then "yes" else "no"}
          autoprune = ${if tmpl.autoprune then "yes" else "no"}
      ''
    ) (attrNames topology.zfs.sanoid.templates)}
  '';

  zfsModprobeConf =
    "options zfs "
    + concatStringsSep " "
      (map
        (name: "${name}=${topology.zfs.modprobeOptions.${name}}")
        (attrNames topology.zfs.modprobeOptions));
in
{
  options.haSan = {
    enable = mkEnableOption "HA SAN conversion";
    nodeName = mkOption {
      type = types.str;
      default = "";
      description = "Topology node name from topology.nix.";
    };
    stateVersion = mkOption {
      type = types.str;
      default = topology.stateVersion;
    };
    manageNetworking = mkOption {
      type = types.bool;
      default = true;
    };
    secretsDir = mkOption {
      type = types.str;
      default = topology.secretsDir;
    };
  };

  config = mkIf cfg.enable (mkMerge [
    {
      assertions = [
        {
          assertion = hasNode;
          message = "haSan.nodeName must match a node in topology.nix.";
        }
      ];
    }

    {
      system.stateVersion = cfg.stateVersion;

      nix.settings.experimental-features = [ "nix-command" "flakes" ];

      networking.hostName = cfg.nodeName;
      networking.hostId = node.hostId;
      networking.extraHosts = hostMappings + "\n";
      networking.useDHCP = false;
      networking.useNetworkd = cfg.manageNetworking;
      networking.firewall.enable = false;

      boot.kernel.sysctl = topology.tcpTunables // {
        "net.ipv4.ip_nonlocal_bind" = "1";
      };

      boot.kernelModules =
        [ "tcp_bbr" ]
        ++ optionals isStorage [ "iscsi_tcp" "target_core_mod" "iscsi_target_mod" ];

      boot.extraModprobeConfig = optionalString isStorage zfsModprobeConf;
      boot.supportedFilesystems = optionals isStorage [ "zfs" ];

      time.timeZone = "UTC";

      environment.systemPackages = basePackages ++ scriptPackages;

      environment.etc."nftables.conf".text = nftablesConf;
      environment.etc."corosync/corosync.conf".text = mkForce corosyncConf;
      environment.etc."ssh/sshd_config.d/99-ha-san.conf".text = sshHardening;

      systemd.network.enable = cfg.manageNetworking;

      systemd.tmpfiles.rules = [
        "d /var/lib/ha-san 0750 root root -"
        "d ${cfg.secretsDir} 0700 root root -"
        "d /var/lib/ha-san/state 0750 root root -"
        "d /run/portblock 0755 root root -"
        "d /var/log/corosync 0755 root root -"
      ] ++ optionals isStorage [
        "d /var/lib/iscsi 0750 root root -"
        "d /etc/target 0755 root root -"
      ];

      users.users.${topology.admin.user} = {
        isNormalUser = true;
        description = "HA SAN administrator";
        extraGroups = [ "wheel" ] ++ optionals (isStorage && hasSmb) [ "smbusers" ];
        openssh.authorizedKeys.keys = [ topology.admin.authorizedKey ];
      };

      users.groups = {
        hacluster = {};
      } // optionalAttrs (isStorage && hasSmb) {
        smbusers = {};
      };

      users.users.hacluster = {
        isSystemUser = true;
        description = "Pacemaker cluster account";
        group = "hacluster";
        home = "/var/lib/hacluster";
        createHome = true;
      };

      security.sudo.wheelNeedsPassword = false;

      services.openssh = {
        enable = true;
        ports = [ topology.admin.sshPort ];
        settings = {
          PermitRootLogin = "no";
          PasswordAuthentication = false;
          KbdInteractiveAuthentication = false;
          PubkeyAuthentication = true;
          MaxAuthTries = 3;
          LoginGraceTime = "30s";
          AllowUsers = topology.admin.allowedUsers;
          X11Forwarding = false;
          AllowTcpForwarding = false;
          ClientAliveInterval = 300;
          ClientAliveCountMax = 2;
        };
      };

      systemd.services.ha-san-nftables = {
        description = "HA SAN nftables policy";
        wantedBy = [ "multi-user.target" ];
        after = [ "local-fs.target" ];
        path = [ pkgs.nftables ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${pkgs.nftables}/bin/nft -f /etc/nftables.conf";
          ExecReload = "${pkgs.nftables}/bin/nft -f /etc/nftables.conf";
          ExecStop = "${pkgs.nftables}/bin/nft flush ruleset";
        };
      };

      systemd.services.ha-san-set-hacluster-password = {
        description = "Set hacluster password from secret file";
        wantedBy = [ "multi-user.target" ];
        before = [ "pcsd.service" ];
        path = [ pkgs.coreutils pkgs.openssl pkgs.shadow ];
        script = ''
          set -euo pipefail
          pass_file=${topology.haclusterPasswordFile}
          if [[ ! -r "$pass_file" ]]; then
            echo "hacluster password file $pass_file not present yet; leaving account unchanged"
            exit 0
          fi
          hashed="$(${pkgs.openssl}/bin/openssl passwd -6 -stdin < "$pass_file")"
          ${pkgs.shadow}/bin/usermod -p "$hashed" hacluster
        '';
        serviceConfig = {
          Type = "oneshot";
        };
      };

      services.corosync.enable = true;
      services.pacemaker.enable = true;

      systemd.services.pacemaker.path = basePackages ++ [ fenceCheckPkg ];
      systemd.services.corosync.path = basePackages ++ [ fenceCheckPkg ];
    }

    (mkIf (pcsPkg != null) {
      systemd.services.pcsd = {
        description = "PCS daemon";
        wantedBy = [ "multi-user.target" ];
        after = [ "network-online.target" "ha-san-set-hacluster-password.service" ];
        wants = [ "network-online.target" ];
        path = basePackages;
        script = ''
          exec pcsd
        '';
        serviceConfig = {
          Restart = "on-failure";
          Type = "simple";
        };
      };
    })

    (mkIf cfg.manageNetworking {
      environment.etc =
        mapAttrs'
          (name: value: nameValuePair "systemd/network/${name}" { text = value; })
          networkdFiles;
    })

    (mkIf isStorage {
      systemd.services.zfs-import-cache.enable = mkForce false;
      systemd.services.zfs-import-scan.enable = mkForce false;
    })

    (mkIf isStorage (mkMerge [
      {
        environment.etc."iscsi/initiatorname.iscsi".text = ''
          InitiatorName=${node.iscsi.initiatorName}
        '';
      }

      (mkIf hasNfs {
        services.nfs.server.enable = true;
        services.nfs.server.exports = exportsText;
        services.nfs.settings = {
          general = {
            pipefs-directory = "/run/rpc_pipefs";
          };
          nfsd = {
            threads = topology.services.nfs.threads;
            vers3 = topology.services.nfs.enableV3;
            vers4 = topology.services.nfs.enableV4;
            "vers4.1" = topology.services.nfs.enableV41;
            delegation = true;
            "grace-time" = topology.services.nfs.graceTime;
            "lease-time" = topology.services.nfs.leaseTime;
          };
          mountd = {
            port = 20048;
          };
        };
        systemd.services.nfs-server.wantedBy = mkForce [];
        systemd.services.nfs-mountd.wantedBy = mkForce [];
      })

      (mkIf hasSmb {
        services.samba = {
          enable = true;
          openFirewall = false;
          settings =
            {
              global = {
                workgroup = topology.services.samba.workgroup;
                "server string" = topology.services.samba.serverString;
                interfaces =
                  concatStringsSep " "
                    (map (v: v.vip) (filter (v: elem "smb" v.services) clientVlans));
                "bind interfaces only" = "yes";
                "server min protocol" = topology.services.samba.minProtocol;
                "client min protocol" = topology.services.samba.minProtocol;
                "server signing" = topology.services.samba.signing;
                "client signing" = topology.services.samba.signing;
                "server smb encrypt" = topology.services.samba.encrypt;
                "map to guest" = "never";
                "restrict anonymous" = "2";
                "obey pam restrictions" = "yes";
                "pam password change" = "yes";
                "log level" = "1 auth_audit:3";
                logging = "syslog";
                "load printers" = "no";
                "disable spoolss" = "yes";
              };
            }
            // listToAttrs (
              map
                (share:
                  nameValuePair share.name ({
                    path = share.path;
                    "read only" = if share.readOnly then "yes" else "no";
                  }
                  // optionalAttrs (share ? validUsers) {
                    "valid users" = share.validUsers;
                  }
                  // optionalAttrs (share.shadowCopy or false) {
                    "vfs objects" = "shadow_copy2";
                    "shadow:snapdir" = ".zfs/snapshot";
                    "shadow:sort" = "desc";
                    "shadow:snapprefix" = "^autosnap_";
                    "shadow:format" = "%Y-%m-%d_%H:%M:%S_";
                  }))
                topology.services.samba.shares
            );
        };

        systemd.targets.samba.wantedBy = mkForce [];
        systemd.services.samba-smbd.wantedBy = mkForce [];
      })

      (mkIf topology.services.cockpit.enable {
        services.cockpit = {
          enable = true;
          openFirewall = false;
          port = topology.network.management.cockpitPort;
          plugins = optionals (cockpitZfsPkg != null) [ cockpitZfsPkg ];
        };

        systemd.sockets.cockpit.wantedBy = mkForce [];
      })

      (mkIf (openIscsiPkg != null) {
        systemd.services.iscsid = {
          description = "open-iscsi daemon";
          wantedBy = [ "multi-user.target" ];
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          path = basePackages;
          script = ''
            exec iscsid -f
          '';
          serviceConfig = {
            Restart = "on-failure";
            Type = "simple";
          };
        };
      })

      (mkIf (targetcliPkg != null) {
        systemd.services.ha-san-lio-backend = {
          description = "Configure backend LIO target for HA SAN";
          wantedBy = [ "multi-user.target" ];
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          path = basePackages;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${lioBackendPkg}/bin/ha-san-lio-backend";
          };
        };
      })

      (mkIf (openIscsiPkg != null && targetcliPkg != null) {
        systemd.services.ha-san-openiscsi-login = {
          description = "Discover and log into peer iSCSI target";
          wantedBy = [ "multi-user.target" ];
          after = [ "network-online.target" "iscsid.service" "ha-san-lio-backend.service" ];
          wants = [ "network-online.target" "iscsid.service" "ha-san-lio-backend.service" ];
          path = basePackages;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${openIscsiLoginPkg}/bin/ha-san-openiscsi-login";
          };
        };
      })

      (mkIf (hasIscsi && targetcliPkg != null) {
        systemd.services.ha-san-sync-iscsi-luns = {
          description = "Synchronize client-facing iSCSI target LUNs from ZVOLs";
          path = basePackages;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${syncClientTargetPkg}/bin/ha-san-sync-client-target";
          };
        };
      })

      (mkIf (pcsPkg != null) {
        systemd.services.pacemaker-node-standby = {
          description = "Graceful Pacemaker standby before shutdown";
          after = [ "pacemaker.service" ];
          requires = [ "pacemaker.service" ];
          wantedBy = [ "multi-user.target" ];
          unitConfig = {
            DefaultDependencies = false;
          };
          path = basePackages;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${pcsPkg}/bin/pcs node unstandby %H";
            ExecStop = [
              "${pcsPkg}/bin/pcs node standby %H"
              "${pkgs.coreutils}/bin/sleep ${toString topology.pacemaker.standbyDrainSeconds}"
            ];
          };
        };
      })

      (mkIf (topology.zfs.sanoid.enable && sanoidPkg != null) {
        environment.etc."sanoid/sanoid.conf".text = sanoidConf;

        systemd.services.sanoid = {
          description = "Sanoid snapshot policy run";
          path = [ sanoidPkg ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${sanoidPkg}/bin/sanoid --cron";
          };
        };

        systemd.timers.sanoid = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "hourly";
            Persistent = true;
            RandomizedDelaySec = "15m";
          };
        };
      })

      (mkIf topology.zfs.scrub.enable {
        systemd.services.ha-san-zfs-scrub = {
          description = "HA SAN ZFS scrub wrapper";
          path = basePackages;
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${zfsScrubPkg}/bin/ha-san-zfs-scrub";
          };
        };

        systemd.timers.ha-san-zfs-scrub = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = topology.zfs.scrub.schedule;
            Persistent = true;
            RandomizedDelaySec = toString topology.zfs.scrub.randomizedDelaySec;
          };
        };
      })
    ]))
  ]);
}
