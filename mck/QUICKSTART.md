# MCK Quickstart

End-to-end deployment of **MongoDB Controllers for Kubernetes (MCK `1.16.0`)**, **Ops Manager `9.0.2`**, a TLS-enabled 3-node **MongoDB `9.0.8-ent`** Replica Set (`rs0`), **MongoDB Search (`mongot`)**, and a realistic product data generator in the `mongodb` namespace.

Requires `kubectl`, `openssl`, `curl`, `sed`, and `jq` (plus `terraform` and `gcloud` if provisioning the GKE cluster from `../terraform`).

## 0. Provision GKE Cluster (Optional)

```bash
cd ../terraform
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars to set project_id and allowed_cidr (e.g. "$(curl -s https://ifconfig.me)/32")

terraform init
terraform apply
$(terraform output -raw get_credentials_command)
cd ../mck
```

## 1. Configure Credentials & Deploy MCK Operator

```bash
# Copy example credentials, customize values, and render 03/10/13 Secret manifests from templates/
cp config.env.example config.env
# Edit config.env (USERNAME, PASSWORD, FIRST_NAME, LAST_NAME)
./00_credentials.sh

kubectl create namespace mongodb

kubectl apply -f 00_pdb.yaml
kubectl apply -f 01_crds.yaml
kubectl apply -f 02_mongodb-kubernetes.yaml
kubectl rollout status deploy/mongodb-kubernetes-operator -n mongodb
```

## 2. Deploy Ops Manager 9 & Configure Project Credentials

```bash
kubectl apply -f 03_opsmgr_secret.yaml
kubectl apply -f 04_opsmgr.yaml

# Waits for Ops Manager admin key secret, creates/fetches orgId + ORG_OWNER API key,
# and writes 06_operator_api_secret.yaml and 07_project.yaml
./05_opsmgr_apikey_orgid.sh

kubectl apply -f 06_operator_api_secret.yaml
kubectl apply -f 07_project.yaml
```

## 3. Generate TLS Certificates & Deploy MongoDB 9 Replica Set

```bash
./08_cert.sh
kubectl apply -f 09_rs.yaml
kubectl rollout status sts/rs0 -n mongodb --timeout=300s
```

## 4. Create Database Users & Deploy MongoDB Search

```bash
kubectl apply -f 10_user_pwd.yaml
kubectl apply -f 11_user.yaml
kubectl apply -f 12_root.yaml
kubectl apply -f 13_search_passwd.yaml
kubectl apply -f 14_search_user.yaml

kubectl apply -f 15_search.yaml
kubectl get mdbs rs0-search -n mongodb -w
```

## 5. Seed Sample Data & Run a Search Query

```bash
# Start Python Faker client pod (seeds 500 products into catalog.products, then inserts 5 every 10s)
kubectl apply -f 16_client.yaml
kubectl logs -f pod/product-client -n mongodb

# Optional: also load official MongoDB sample datasets (sample_mflix, etc.)
./util/load_sample_dataset.sh

# Connect to rs0 with mongosh over TLS inside rs0-0 (uses PASSWORD from config.env)
./17_connect.sh

# Print external connection string (with username, password, and TLS CA path) for MongoDB Compass or local code
./18_connection_string.sh
```

Inside `mongosh`:

```javascript
db.products.createSearchIndex("default", { mappings: { dynamic: true } })
db.products.getSearchIndexes()

db.products.aggregate([
  {
    $search: {
      index: "default",
      text: {
        query: "wireless bluetooth titanium",
        path: ["name", "description", "features", "category"]
      }
    }
  },
  {
    $project: {
      _id: 0,
      name: 1,
      category: 1,
      price: 1,
      score: { $meta: "searchScore" }
    }
  },
  { $limit: 5 }
])
```
