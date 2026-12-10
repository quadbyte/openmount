# Provider Support Matrix

Verified against rclone v1.68.2 (the version OpenMount manages) on
2026-12-10. Evidence: `rclone help backends` for the authoritative
backend list, `rclone config create <type> --non-interactive` for
experimental verification, and `Sources/OpenMountCore/Models/
ProviderCatalog.swift` for the wizard's actual provider list.

## The finding

The README says "70+ cloud providers (anything rclone supports)." This
is technically true for what rclone CAN mount (61 backend types, 37
S3-compatible sub-providers = 87+ distinct services), but the wizard
only offers **5 providers**. The 87 number is the engine's capability;
5 is the user's wizard experience.

Users who want Backblaze B2, Box, pCloud, Mega, WebDAV, or any other
non-wizard backend must manually edit OpenMount's rclone.conf (the
README FAQ documents this path).

## Tier 1: Wizard-supported (5 providers, ~40 distinct services)

| Wizard provider | rclone type | Auth | Services covered |
|---|---|---|---|
| Google Drive | `drive` | OAuth (browser) | 1 |
| OneDrive | `onedrive` | OAuth (browser) | 1 (personal + business) |
| Dropbox | `dropbox` | OAuth (browser) | 1 |
| S3 / S3-compatible | `s3` | Credentials (form) | 37 sub-providers: AWS, Cloudflare R2, DigitalOcean Spaces, Minio, Wasabi, Linode, Scaleway, Backblaze B2 (S3-compat mode), Alibaba OSS, Tencent COS, and 27 more |
| SFTP | `sftp` | Credentials (form) | Any SSH/SFTP server |

All 5 verified: `rclone config create` returns the expected state for
each (OAuth providers return an oauth-islocal state; credential
providers accept parameters directly).

## Tier 2: rclone supports, wizard does not offer (56 backends)

### OAuth backends (13 not in wizard - need browser sign-in flow)

| Backend | Service |
|---|---|
| box | Box |
| pcloud | pCloud |
| yandex | Yandex Disk |
| zoho | Zoho WorkDrive |
| jottacloud | Jottacloud |
| hidrive | HiDrive |
| mailru | Mail.ru Cloud |
| pikpak | PikPak |
| premiumizeme | premiumize.me |
| putio | Put.io |
| sharefile | Citrix ShareFile |
| sugarsync | SugarSync |
| gphotos | Google Photos |

### Credential backends (22 not in wizard - need form fields)

| Backend | Service |
|---|---|
| azureblob | Azure Blob Storage |
| azurefiles | Azure Files |
| b2 | Backblaze B2 (native API) |
| fichier | 1Fichier |
| ftp | FTP |
| gcs | Google Cloud Storage |
| gofile | Gofile |
| hdfs | Hadoop HDFS |
| http | HTTP |
| internetarchive | Internet Archive |
| koofr | Koofr |
| mega | Mega |
| opendrive | OpenDrive |
| oos | Oracle Cloud Object Storage |
| pixeldrain | Pixeldrain |
| protondrive | Proton Drive |
| qingstor | QingCloud |
| seafile | Seafile |
| smb | SMB / CIFS |
| storj | Storj |
| swift | OpenStack Swift |
| webdav | WebDAV |

(Plus 13 more niche credential backends: filefabric, filescom,
imagekit, linkbox, netstorage, quatrix, rclone, sia, tardigrade,
ulozto, uptobox)

### Overlay backends (8 - wrap other remotes, not standalone)

alias, cache, chunker, combine, compress, crypt, hasher, union.
(OpenMount already supports crypt as a per-drive overlay option.)

### Local/special (2)

local (disk), memory (RAM).

## Recommendation

Either:
1. Fix the claim: "5 providers in the wizard covering 40+ services;
   60+ more via manual rclone.conf configuration"
2. Or expand the wizard: each credential backend is additive
   (ProviderCatalog design), and the highest-impact additions would
   be B2, WebDAV, FTP, SMB, and Box

The product choice is yours. The evidence says the engine supports
far more than the wizard exposes.
