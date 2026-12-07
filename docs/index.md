---
hide:
  - navigation
  - toc
---

<div align="center">

<img src="https://raw.githubusercontent.com/soulwhisper/home-ops/refs/heads/main/docs/_assets/logo.png" style="width: 144px; height: 144px; vertical-align: middle;"/>

</div>

## <img src="https://fonts.gstatic.com/s/e/notoemoji/latest/1f680/512.gif" alt="🚀" style="width: 20px; height: 20px; vertical-align: middle;"> My Home Operations repository <img src="https://fonts.gstatic.com/s/e/notoemoji/latest/1f6a7/512.gif" alt="🚧" style="width: 20px; height: 20px; vertical-align: middle;"> {: style="text-align: center" }

<div align="center">

_... managed by Flux, Renovate and GitHub Actions_ <img src="https://fonts.gstatic.com/s/e/notoemoji/latest/1f916/512.gif" alt="🤖" style="width: 20px; height: 20px; vertical-align: middle;">

  <p>
    <a href="https://discord.gg/home-operations">
      <img src="https://img.shields.io/discord/673534664354430999?style=for-the-badge&label&logo=discord&logoColor=white&color=blue" alt="Discord">
    </a>
    <a href="https://deepwiki.com/soulwhisper/home-ops">
      <img src="https://img.shields.io/badge/deepwiki-purple?style=for-the-badge&label=&logo=deepl&logoColor=white&color=blue" alt="DeepWiki">
    </a>
  </p>

</div>

### <img src="https://fonts.gstatic.com/s/e/notoemoji/latest/1f4a1/512.gif" alt="💡" style="width: 16px; height: 16px; vertical-align: middle;"> Overview

This repository serves as a monorepository for the comprehensive infrastructure and Kubernetes cluster powering my home-ops. At its core, it orchestrates a high-performance **Talos Linux** cluster deeply integrated with an **Enterprise Layer 3** network fabric and a **Synology** storage backbone.

The project strictly adheres to **Infrastructure as Code (IaC)** and **GitOps** principles to ensure declarative, repeatable, and version-controlled management across the entire stack—from bare-metal provisioning to application delivery.

### Key Characteristics

- **Kubernetes on Metal:** Built on [Talos Linux](https://www.talos.dev) using M.2 NVMe storage, optimizing for performance and immutability.
- **Networking:** A Layer 3 core switch uses BGP/BFD with [Cilium](https://github.com/cilium/cilium) on the Talos nodes.
- **Hybrid Storage:** Leveraging **Synology** for centralized NFS/S3 object storage alongside localized high-performance [Rook-Ceph](https://github.com/rook/rook) block storage.
- **Automated Operations:** [Flux](https://github.com/fluxcd/flux2) for GitOps, [GitHub Actions](https://github.com/features/actions) for CI, and [Renovate](https://github.com/renovatebot/renovate) for CI, Synology, Kubernetes, and Talos dependency updates.
- **Kubernetes Lifecycle:** [Dependency upgrades](infrastructure/kubernetes.md#dependency-upgrades) open PRs without Dashboard approval. Minor/patch updates automerge after CI except for infrastructure, shared sources, monitoring core, servitor apps, and Scrypted; every major update requires human review.
