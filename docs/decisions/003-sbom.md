# 003: SBOM generation for the golden image

**Status:** Accepted, 2026-12-18
**Requirement:** Open requirement 3, SBOM generation

## Problem

Once the golden image is built, we need to know **exactly what is inside it**. Without a list of packages and versions, we cannot answer "are we affected?" when a new CVE comes out, and we cannot prove which software shipped in which image version.

## Options considered

| Option | Pros | Cons |
|---|---|---|
| **Syft** (chosen) | Free single binary, understands the RPM database, writes CycloneDX and SPDX, made by the same team as Grype (decision 004) so formats match | Cannot read a qcow2 file directly |
| Trivy (SBOM mode) | One tool for SBOM and scanning | Also cannot read qcow2 directly; I wanted the SBOM and the scanner to be separate, replaceable steps |
| `rpm -qa` list | No extra tool | Not a standard format, no package URLs (purl), scanners cannot use it |

Format: **CycloneDX JSON** over SPDX, because it is security focused, widely supported by scanners and Grype reads it directly.

## Choice

**Syft v1.58.0**, output **CycloneDX JSON**.

How it works, because Syft cannot open a disk image:

1. `virt-copy-out` (from `guestfs-tools`, run with `LIBGUESTFS_BACKEND=direct`) copies the **RPM database** out of the qcow2 without booting it. On AlmaLinux 10 the RPM database lives at **`/usr/lib/sysimage/rpm`**, not the old `/var/lib/rpm`.
2. `syft dir:<copied folder>` reads that database.
3. The SBOM is written to `reports/sbom-alma10-golden-v<IMAGE_VERSION>.cdx.json`.

Result for the golden image: **442 packages**.

**Versioning:** the file name carries the same `IMAGE_VERSION` as the qcow2 (`alma10-golden-v<IMAGE_VERSION>`), so each image version has exactly one matching SBOM.
**Archiving:** Jenkins `archiveArtifacts` stores it with the build, next to the scan and Goss reports.

## Limits (what the SBOM does not show)

- Only software **installed as RPMs**. Anything copied in by hand, pip packages outside RPM, or downloaded binaries are not listed.
- It describes the **unhardened golden image**, not the final VMs. Packages Lockdown or Goss add later (for example `tar`, `goss`, `aide`) are not in it.
- No configuration: it says `openssh-server` is installed, not how it is configured.
- No firmware, kernel modules loaded at runtime, or running services.
- It is a snapshot at build time. Packages updated later by `dnf update` on a VM are not reflected.

## Placement

In the **SBOM + vulnerability gate** stage, right after the image build and before Terraform uses the image. The SBOM must describe the exact artifact we deploy, so it can only run once the image exists, and it must run before deploy so the vulnerability gate (004) can stop a bad image from being used.

When `BUILD_IMAGE=false`, Packer is skipped but the SBOM and the vulnerability gate still run on the existing image of that version. The vulnerability database changes daily, so an old image is re-checked before every deploy.

## Gate

- **Fails the build:** Syft fails, the RPM database is not found, or the SBOM file is empty.
- **Only warns:** nothing. The SBOM itself is not a pass/fail check; the vulnerability gate is in decision 004.

## Exceptions

Not applicable to the SBOM itself (it is a fact, not a judgement). If the SBOM cannot be generated for a build, that image version must not be deployed. In a real organisation the **release manager** would sign off before any image ships without an SBOM.
