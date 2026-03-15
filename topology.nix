{
  stateVersion = "25.11";
  secretsDir = "/var/lib/ha-san/secrets";
  haclusterPasswordFile = "/var/lib/ha-san/secrets/hacluster-password";

  clusterName = "san-cluster";

  admin = {
    user = "storageadmin";
    sshPort = 22;
    allowedUsers = [ "storageadmin" ];
    authorizedKey = "ssh-ed25519 AAAA... your-key-here";
  };

  firewallRateLimitEnabled = true;

  network = {
    management = {
      interface = "eno1";
      subnet = "10.20.20.0/24";
      prefixLength = 24;
      mtu = 1500;
      vip = "10.20.20.10";
      vipPrefixLength = 24;
      cockpitPort = 9090;
      description = "Corosync, Pacemaker, SSH, IPMI";
    };

    storage = {
      interface = "ens3f0";
      subnet = "10.10.10.0/24";
      prefixLength = 24;
      mtu = 9000;
      description = "iSCSI replication between storage nodes";
    };

    clientParent = "ens3f1";

    clientVlans = [
      {
        name = "enduser";
        id = 30;
        subnet = "10.30.30.0/24";
        prefixLength = 24;
        mtu = 9000;
        vip = "10.30.30.10";
        vipPrefixLength = 24;
        services = [ "nfs" "smb" ];
        description = "End-user NFS/SMB";
      }
      {
        name = "hypervisor";
        id = 40;
        subnet = "10.40.40.0/24";
        prefixLength = 24;
        mtu = 9000;
        vip = "10.40.40.10";
        vipPrefixLength = 24;
        services = [ "iscsi" "ssh" ];
        description = "Hypervisor iSCSI";
        iscsi = {
          dataset = "iscsi/hypervisor";
          acls = [
            "iqn.2025-01.lab.home:proxmox-a"
            "iqn.2025-01.lab.home:proxmox-b"
          ];
        };
      }
    ];
  };

  corosync = {
    transport = "knet";
    token = 4000;
    consensus = 4800;
    join = 1000;
    maxMessages = 20;
    cryptoCipher = "aes256";
    cryptoHash = "sha256";
    nodes = [
      { name = "storage-a"; nodeid = 1; }
      { name = "storage-b"; nodeid = 2; }
      { name = "quorum"; nodeid = 3; }
    ];
  };

  pacemaker = {
    preferredNode = "storage-a";
    resourceStickiness = 200;
    standbyDrainSeconds = 15;
  };

  tcpTunables = {
    "net.core.rmem_max" = "16777216";
    "net.core.wmem_max" = "16777216";
    "net.ipv4.tcp_rmem" = "4096 87380 16777216";
    "net.ipv4.tcp_wmem" = "4096 65536 16777216";
    "net.ipv4.tcp_congestion_control" = "bbr";
    "net.core.default_qdisc" = "fq";
  };

  stonith = {
    verify = true;
    nodes = {
      storage-a = {
        method = "ipmi";
        ip = "10.20.20.101";
        user = "bmcadmin";
        passwordFile = "/var/lib/ha-san/secrets/storage-a-ipmi-password";
      };

      storage-b = {
        method = "kasa";
        ip = "10.20.20.202";
      };
    };
  };

  iscsi = {
    iqnPrefix = "iqn.2025-01.lab.home";
    clientTargetIqn = "iqn.2025-01.lab.home:san-client-target";
    backendAuth = {
      chapUser = "iscsi-repl-user";
      chapPasswordFile = "/var/lib/ha-san/secrets/backend-chap-password";
      mutualChapUser = "iscsi-target-user";
      mutualChapPasswordFile = "/var/lib/ha-san/secrets/backend-mutual-chap-password";
    };
    replacementTimeout = 5;
    noopOutInterval = 2;
    noopOutTimeout = 2;
    loginTimeout = 10;
    queueDepth = 32;
    cmdsMax = 128;
  };

  services = {
    nfs = {
      enable = true;
      enableV3 = false;
      enableV4 = true;
      enableV41 = true;
      threads = 8;
      graceTime = 45;
      leaseTime = 45;
      exports = [
        {
          path = "/san-pool/nfs";
          clients = "10.30.30.0/24";
          options = "rw,sync,no_subtree_check,root_squash,sec=sys";
        }
        {
          path = "/san-pool/k3s-pv";
          clients = "10.30.30.0/24";
          options = "rw,sync,no_subtree_check,root_squash,sec=sys";
        }
      ];
    };

    samba = {
      enable = true;
      workgroup = "HOMELAB";
      serverString = "HA SAN SMB";
      minProtocol = "SMB3";
      signing = "required";
      encrypt = "required";
      shares = [
        {
          name = "shared";
          path = "/san-pool/smb";
          readOnly = false;
          validUsers = "@smbusers";
          shadowCopy = true;
        }
      ];
    };

    cockpit = {
      enable = true;
    };
  };

  zfs = {
    poolName = "san-pool";
    ashift = 12;
    poolOptions = {
      multihost = "on";
      autotrim = "on";
      autoreplace = "on";
    };
    datasetOptions = {
      acltype = "posixacl";
      compression = "lz4";
      dnodesize = "auto";
      xattr = "sa";
      atime = "off";
    };
    modprobeOptions = {
      zfs_vdev_scheduler = "none";
      zfs_txg_timeout = "30";
      zfs_resilver_min_time_ms = "27000";
      zfs_resilver_delay = "0";
      zfs_nocacheflush = "1";
    };
    datasets = [
      {
        name = "san-pool/nfs";
        properties = {
          sharenfs = "off";
          recordsize = "128k";
        };
      }
      {
        name = "san-pool/smb";
        properties = {
          sharesmb = "off";
          recordsize = "128k";
          snapdir = "visible";
        };
      }
      {
        name = "san-pool/iscsi";
        properties = {
          primarycache = "metadata";
        };
      }
      {
        name = "san-pool/iscsi/hypervisor";
        properties = {
          primarycache = "metadata";
        };
      }
      {
        name = "san-pool/k3s-pv";
        properties = {
          recordsize = "128k";
        };
      }
    ];
    scrub = {
      enable = true;
      schedule = "*-*-01 02:00:00";
      randomizedDelaySec = 1800;
      skipOnDegraded = true;
      minIntervalDays = 25;
    };
    sanoid = {
      enable = true;
      datasets = [
        { name = "san-pool/nfs"; template = "production"; recursive = true; }
        { name = "san-pool/smb"; template = "production"; recursive = true; }
        { name = "san-pool/iscsi"; template = "vm_storage"; recursive = true; }
      ];
      templates = {
        production = {
          hourly = 24;
          daily = 30;
          monthly = 6;
          yearly = 0;
          autosnap = true;
          autoprune = true;
        };
        vm_storage = {
          hourly = 12;
          daily = 14;
          monthly = 3;
          yearly = 0;
          autosnap = true;
          autoprune = true;
        };
      };
    };
  };

  nodes = {
    storage-a = {
      role = "storage";
      hostId = "0a141401";
      addresses = {
        management = "10.20.20.1";
        storage = "10.10.10.1";
        clients = {
          enduser = "10.30.30.1";
          hypervisor = "10.40.40.1";
        };
      };
      iscsi = {
        targetIqn = "iqn.2025-01.lab.home:storage-a";
        initiatorName = "iqn.2025-01.lab.home:initiator-a";
        peerNode = "storage-b";
        peerIp = "10.10.10.2";
        peerTargetIqn = "iqn.2025-01.lab.home:storage-b";
        localDisks = [
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_0"; label = "data-a-0"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_1"; label = "data-a-1"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_2"; label = "data-a-2"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_3"; label = "data-a-3"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_4"; label = "data-a-4"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_5"; label = "data-a-5"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_6"; label = "data-a-6"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_7"; label = "data-a-7"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_8"; label = "data-a-8"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_9"; label = "data-a-9"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_10"; label = "data-a-10"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_A_11"; label = "data-a-11"; }
        ];
      };
    };

    storage-b = {
      role = "storage";
      hostId = "0a141402";
      addresses = {
        management = "10.20.20.2";
        storage = "10.10.10.2";
        clients = {
          enduser = "10.30.30.2";
          hypervisor = "10.40.40.2";
        };
      };
      iscsi = {
        targetIqn = "iqn.2025-01.lab.home:storage-b";
        initiatorName = "iqn.2025-01.lab.home:initiator-b";
        peerNode = "storage-a";
        peerIp = "10.10.10.1";
        peerTargetIqn = "iqn.2025-01.lab.home:storage-a";
        localDisks = [
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_0"; label = "data-b-0"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_1"; label = "data-b-1"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_2"; label = "data-b-2"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_3"; label = "data-b-3"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_4"; label = "data-b-4"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_5"; label = "data-b-5"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_6"; label = "data-b-6"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_7"; label = "data-b-7"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_8"; label = "data-b-8"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_9"; label = "data-b-9"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_10"; label = "data-b-10"; }
          { device = "/dev/disk/by-id/ata-PLACEHOLDER_DISK_B_11"; label = "data-b-11"; }
        ];
      };
    };

    quorum = {
      role = "quorum";
      hostId = "0a141403";
      addresses = {
        management = "10.20.20.3";
      };
    };
  };
}
