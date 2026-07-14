# Cloud Run Python Minimal Template

FastAPIで小規模なAPI・定期実行ツールを作り、GitHubの`main`ブランチへのpushでCloud Runへ自動デプロイするための最小テンプレートです。

想定用途:

- Cloud Schedulerから定期実行する処理
- Linear、Google Calendar、SlackなどのAPI連携
- 小規模なWebhook受信
- フロントエンドを持たない社内用ツール

## 構成

```text
.
├── main.py
├── requirements.txt
├── Dockerfile
├── .github/
│   └── workflows/
│       └── deploy.yml
├── .gitignore
├── .dockerignore
└── README.md
```

## ローカル開発

ローカル環境もDockerで起動します。これにより、手元のPythonバージョンに依存せず、本番のCloud Runと同じPython 3.12環境で動作確認できます。

### 起動

初回起動時、または依存関係を変更した場合は、イメージをビルドして起動します。

```bash
docker compose up --build
```

バックグラウンドで起動する場合:

```bash
docker compose up --build -d
```

### 通常の起動

すでにイメージをビルド済みで、`main.py`などのPythonコードだけを変更している場合は、再ビルド不要です。

```bash
docker compose up
```

`compose.yaml`でローカルファイルをコンテナへマウントし、Uvicornの`--reload`を有効にしているため、コードを保存すると自動的に再読み込みされます。

### 再ビルドが必要な変更

以下を変更した場合は、`--build`を付けて起動します。

* `requirements.txt`
* `Dockerfile`
* Pythonのバージョン
* OSパッケージ
* その他、コンテナイメージの構成に関わる設定

```bash
docker compose up --build
```

### 停止

起動中のコンテナを停止・削除します。

```bash
docker compose down
```

### ログ確認

```bash
docker compose logs -f
```


### 動作確認

アプリ起動後、以下へアクセスします。

```bash
curl http://localhost:8080/health
```

処理実行用エンドポイント:

```bash
curl -X POST http://localhost:8080/run
```

### 基本的な使い分け

```text
普段の起動
docker compose up

依存関係やDockerfileを変更した場合
docker compose up --build

バックグラウンド起動
docker compose up -d

停止
docker compose down
```

なお、Composeを使う場合は`docker build up`ではなく、`docker compose up --build`を使用します。



## 新しいツールを作る

このリポジトリをGitHub上でTemplate repositoryに設定します。

1. GitHubでこのリポジトリを開く
2. `Settings`
3. `General`
4. `Template repository`にチェック
5. `Use this template`から新しいリポジトリを作成

作成後、主に変更するのは`main.py`です。

```python
@app.post("/run")
def run():
    # ここに処理を書く
    return {"ok": True}
```

## Google Cloud 設定でやること

### 1. リポジトリにWIF権限を付与する

まず対象プロジェクトを確認します。

```bash
gcloud config get-value project
```

`private-tools`のプロジェクトIDでなければ切り替えます。

```bash
gcloud config set project YOUR_PRIVATE_TOOLS_PROJECT_ID
```

次に、対象リポジトリ名を指定します。

```bash
export GITHUB_REPOSITORY="inu-wanwan/YOUR_REPOSITORY"
```

例：

```bash
export GITHUB_REPOSITORY="inu-wanwan/linear-calendar-sync"
```

そのうえで、以下を実行します。

```bash
PROJECT_ID="$(gcloud config get-value project)"

PROJECT_NUMBER="$(
  gcloud projects describe "$PROJECT_ID" \
    --format="value(projectNumber)"
)"

DEPLOY_SA="github-deployer@$PROJECT_ID.iam.gserviceaccount.com"

gcloud iam service-accounts add-iam-policy-binding "$DEPLOY_SA" \
  --role="roles/iam.workloadIdentityUser" \
  --member="principalSet://iam.googleapis.com/projects/$PROJECT_NUMBER/locations/global/workloadIdentityPools/github-pool/attribute.repository/$GITHUB_REPOSITORY"
```

これで、そのGitHubリポジトリのActionsがGCPへデプロイできるようになります。

### 2. `main`へpushする

コードを書いたら、そのままpushします。

```bash
git add .
git commit -m "Initial implementation"
git push origin main
```

`deploy.yml`が自動で、

```text
GitHub Actions
→ GCP認証
→ Cloud Runへデプロイ
```

を実行します。

Cloud Runのサービス名はリポジトリ名から自動取得されます。

```yaml
CLOUD_RUN_SERVICE: ${{ github.event.repository.name }}
```

したがって、毎回必要なのは実質これだけです。

```text
1. リポジトリへWIF権限を付与
2. mainへpush
```

APIキーや定期実行が必要なツールだけ、後からSecret ManagerやCloud Schedulerを追加します。

## Cloud Schedulerから定期実行する

### 1. Scheduler用サービスアカウントを作成

```bash
gcloud iam service-accounts create cloud-run-scheduler \
  --display-name="Cloud Run Scheduler"
```

### 2. Cloud Run呼び出し権限を付与

```bash
gcloud run services add-iam-policy-binding YOUR_SERVICE_NAME \
  --region=asia-northeast1 \
  --member="serviceAccount:cloud-run-scheduler@YOUR_PROJECT_ID.iam.gserviceaccount.com" \
  --role="roles/run.invoker"
```

### 3. Scheduler APIを有効化

```bash
gcloud services enable cloudscheduler.googleapis.com
```

### 4. 定期実行ジョブを作成

毎時実行する例です。

```bash
SERVICE_URL=$(gcloud run services describe YOUR_SERVICE_NAME \
  --region=asia-northeast1 \
  --format="value(status.url)")
```

```bash
gcloud scheduler jobs create http YOUR_JOB_NAME \
  --location=asia-northeast1 \
  --schedule="0 * * * *" \
  --time-zone="Asia/Tokyo" \
  --uri="$SERVICE_URL/run" \
  --http-method=POST \
  --oidc-service-account-email="cloud-run-scheduler@YOUR_PROJECT_ID.iam.gserviceaccount.com" \
  --oidc-token-audience="$SERVICE_URL"
```

手動実行:

```bash
gcloud scheduler jobs run YOUR_JOB_NAME \
  --location=asia-northeast1
```

## 環境変数を設定する

秘密情報でない値は、Cloud Runの環境変数として設定できます。

```bash
gcloud run services update YOUR_SERVICE_NAME \
  --region=asia-northeast1 \
  --set-env-vars="ENVIRONMENT=production"
```

Python側では次のように取得します。

```python
import os

environment = os.environ.get("ENVIRONMENT", "development")
```

## Secret Managerを使う

APIキーなどの秘密情報はSecret Managerへ保存します。

### 1. Secretを作成

```bash
printf "YOUR_SECRET_VALUE" | \
gcloud secrets create LINEAR_API_KEY \
  --data-file=-
```

### 2. Cloud Runの実行サービスアカウントへ権限を付与

まず、Cloud Runが使用するサービスアカウントを確認します。

```bash
gcloud run services describe YOUR_SERVICE_NAME \
  --region=asia-northeast1 \
  --format="value(spec.template.spec.serviceAccountName)"
```

そのサービスアカウントへ権限を付与します。

```bash
gcloud secrets add-iam-policy-binding LINEAR_API_KEY \
  --member="serviceAccount:YOUR_RUNTIME_SERVICE_ACCOUNT" \
  --role="roles/secretmanager.secretAccessor"
```

### 3. Cloud RunへSecretを設定

```bash
gcloud run services update YOUR_SERVICE_NAME \
  --region=asia-northeast1 \
  --set-secrets="LINEAR_API_KEY=LINEAR_API_KEY:latest"
```

Python側では通常の環境変数として取得できます。

```python
import os

linear_api_key = os.environ["LINEAR_API_KEY"]
```

## 公開APIとして使う場合

Webhookなど、外部サービスから認証なしで呼び出す必要がある場合は、Workflowの以下を変更します。

```yaml
flags: >-
  --min=0
  --allow-unauthenticated
```

公開する場合は、エンドポイントごとに次のような独自認証を追加してください。

- Webhook署名検証
- APIキー
- HMAC
- OAuth
- IP制限

単に`--allow-unauthenticated`へ変更するだけで運用しないでください。

## デプロイされない場合の確認事項

### GitHub Actionsの認証に失敗する

確認項目:

- `GCP_WORKLOAD_IDENTITY_PROVIDER`が完全なリソース名か
- `GCP_SERVICE_ACCOUNT`が正しいか
- 対象GitHubリポジトリに`roles/iam.workloadIdentityUser`が付いているか
- Workflowに`id-token: write`があるか

### Cloud Buildで失敗する

確認項目:

- `requirements.txt`の依存関係
- Dockerfile
- デプロイ用サービスアカウントの権限
- 必要なGCP APIが有効か

### Cloud Runが起動しない

Cloud Runでは、アプリが環境変数`PORT`で指定されたポートをlistenする必要があります。

このテンプレートでは以下で対応しています。

```dockerfile
CMD ["sh", "-c", "uvicorn main:app --host 0.0.0.0 --port ${PORT}"]
```

ログ確認:

```bash
gcloud run services logs read YOUR_SERVICE_NAME \
  --region=asia-northeast1
```

## 運用方針

- 1ツールまたは1ドメインにつき1リポジトリ
- 1リポジトリにつき1 Cloud Runサービス
- `main`へのpushで自動デプロイ
- `min instances = 0`
- 原則として非公開
- 定期実行はCloud Scheduler
- APIキーはSecret Manager
- 必要になってからテストやファイル分割を追加