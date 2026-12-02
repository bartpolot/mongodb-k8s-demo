# MongoDB Enterprise + Ops Manager + MongoDB Search on Kubernetes (MCK)

End-to-end demo deploying **MongoDB Controllers for Kubernetes (MCK `1.16.0`)**, **Ops Manager `9.0.2`**, a 3-node TLS-secured **MongoDB Enterprise `9.0.2`** replica set (`rs0`), and **MongoDB Search (`mongot` `1.70.1`)** on a network-protected Google Kubernetes Engine (GKE) cluster.

---

## Repository Layout

- **[`terraform/`](terraform/README.md)** — Terraform configuration to provision a dedicated VPC, Cloud NAT, CIDR-restricted firewall rules, and a private-node GKE cluster on Google Cloud Platform.
- **[`mck/`](mck/README.md)** — Numbered Kubernetes manifests, credential/certificate bootstrap scripts, sample workload generator, and `mongosh` helpers for deploying MCK, Ops Manager 9, MongoDB 9, and MongoDB Search:
  - **[`mck/QUICKSTART.md`](mck/QUICKSTART.md)** — Copy-paste command sequence from cluster creation to `$search` queries.
  - **[`mck/README.md`](mck/README.md)** — Architecture overview and file-by-file reference.
  - **`mck/templates/`** & **`mck/00_credentials.sh`** — Template Kubernetes Secrets populated from a central, gitignored `mck/config.env` file.
  - **`mck/certs/`** — OpenSSL SAN configuration (`san.cnf`) and locally generated PKI keys/certificates produced by `08_cert.sh`.
  - **`mck/util/`** — Optional sample dataset loader (`mongorestore`) and TLS rotation/troubleshooting scripts.

---

## Quickstart

### 1. Provision GKE Infrastructure (Optional)

If you do not already have a Kubernetes cluster, provision a network-protected GKE cluster using Terraform (see [`terraform/README.md`](terraform/README.md) for prerequisites and variables):

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars to set project_id and allowed_cidr (e.g. "$(curl -s https://ifconfig.me)/32")

terraform init
terraform apply
$(terraform output -raw get_credentials_command)
cd ..
```

### 2. Configure Credentials & Deploy MongoDB Stack

Follow [`mck/QUICKSTART.md`](mck/QUICKSTART.md) to configure your credentials (`mck/config.env`), deploy the MCK operator, Ops Manager 9, TLS certificates, the `rs0` replica set, `MongoDBSearch` (`mongot`), and run a `$search` aggregation query:

```bash
cd mck
cp config.env.example config.env
# Edit config.env to set USERNAME, PASSWORD, FIRST_NAME, and LAST_NAME
./00_credentials.sh
```

See [`mck/QUICKSTART.md`](mck/QUICKSTART.md) for the remaining `kubectl apply` steps.

---

## License

This repository is released under the [Do What The Fuck You Want To Public License (WTFPL v2)](LICENSE).
