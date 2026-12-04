# Andes Market en Amazon EKS (S09 · AP7)

Tienda de 3 capas (frontend Nginx, API Node.js, PostgreSQL) sobre EKS, con red y clúster en Terraform.

**Video:** [carpeta en Google Drive](https://drive.google.com/drive/folders/1vb1zCTZN9-I9wuABlqb4vHwbg-4UYYDL?usp=sharing) · **Informe:** [docs/informe.pdf](docs/informe.pdf) · **Diagrama:** [docs/arquitectura.svg](docs/arquitectura.svg)

| Carpeta | Contenido |
| --- | --- |
| `infra/` | Terraform: VPC, EKS, node group, Pod Identity, ECR, Budget y rol OIDC de GitHub |
| `apps/` | Código y Dockerfile de `frontend` y `api` |
| `k8s/` | Kustomize: `base`, `overlays/eks` (ALB, EBS gp3) y `overlays/local` (minikube) |
| `.github/workflows/` | Validación, build, push a ECR y despliegue con OIDC |
| `load-test/` | Prueba de carga con k6 |
| `scripts/` | Crear, destruir, probar y recolectar evidencias |
| `docs/` | Informe, diagrama y evidencias |

> Región: `us-east-2`. La cuenta personal bloquea `us-east-1` con una SCP; para usar otra, cambiar `region` en `infra/variables.tf` y `AWS_REGION` en el workflow.

## Requisitos

AWS CLI v2 autenticado, Terraform >= 1.6, kubectl (versión menor compatible con 1.36), Docker, Git y Bash (en Windows, Git Bash).
Terraform instala los charts de Helm, por lo que no hace falta el binario `helm`.

## Crear todo

```bash
cp infra/terraform.tfvars.example infra/terraform.tfvars   # poner el correo del Budget
bash scripts/up.sh
```

El script imprime la URL de la tienda y `AWS_ROLE_ARN`. Para activar el despliegue, en GitHub:
*Settings > Secrets and variables > Actions > Variables*, crear `AWS_ROLE_ARN` con ese valor. Luego, cada push a `main` despliega la API.

La contraseña de la base se genera al azar en el clúster (`scripts/secret.sh`); no está en Git ni en el estado de Terraform.

## Pruebas y evidencias

Ejecutar en este orden, antes de activar el pipeline:

```bash
export BASE_URL=http://$(kubectl -n andes-prod get ingress andes -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
export IMAGE=$(terraform -chdir=infra output -raw ecr_registry)/andes-api
bash scripts/evidencias.sh                             # fases 1 a 6 y logs
bash scripts/hpa-test.sh docs/evidencias/aws           # fase 7
bash scripts/rolling-test.sh docs/evidencias/aws       # fase 8
bash scripts/preguntas-test.sh docs/evidencias/aws     # preguntas 2 y 3
node docs/build.mjs                                    # regenera el PDF
```

## Destruir todo

```bash
bash scripts/down.sh
```

Borra primero el namespace (para que los controladores eliminen el ALB y el volumen EBS), luego ejecuta `terraform destroy` y verifica que no queden recursos. Después, borrar la variable `AWS_ROLE_ARN` de GitHub.

## Probar en local (minikube)

```bash
minikube start --addons=metrics-server,ingress
docker build -t andes-api:v1.0.0 apps/api && docker build --build-arg APP_VERSION=v1.0.0 -t andes-frontend:v1.0.0 apps/frontend
minikube image load andes-api:v1.0.0 andes-frontend:v1.0.0
bash scripts/secret.sh && kubectl apply -k k8s/overlays/local
```
