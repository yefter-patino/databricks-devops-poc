# Step-by-Step Guide — Databricks DevOps POC

This guide walks you through **every step** of building and running the POC, explaining **what** you're doing and **why** at each point. Work through it top to bottom — total hands-on time is about 60–90 minutes.

---

## Phase 0 — Understand what you're building (5 min, no commands)

You are building the exact pattern the JD describes, with three layers:

1. **Terraform (IaC layer)** creates the infrastructure once:
   - On the **Azure side**: a resource group and a storage account (the "landing zone" where raw data files would arrive in a real project).
   - On the **Databricks side**: a **Job** — a saved definition that says "run this notebook on this cluster". This is the key trick: Terraform talks to TWO providers (`azurerm` and `databricks`) in the same project. That's a senior-level talking point.

2. **The notebook (data layer)** is a simple PySpark ETL: load → clean → aggregate. It runs on a **job cluster** — a temporary single-node cluster that's created when the job starts and deleted when it ends, so you only pay for run minutes.

3. **Azure DevOps (CI/CD layer)** is what makes it DevOps:
   - **CI (Validate stage):** every push to `main` checks Python syntax and Terraform code, then publishes the notebook as a **build artifact**.
   - **CD (Deploy stage):** downloads that artifact, uploads the notebook into your Databricks workspace, and triggers the job.

### Translating to the JD's tools (memorize this table)

The JD asks for GitLab CI + Harness + Nexus. You're building the identical pattern with Azure DevOps, and every concept maps 1:1:

| JD tool / concept | What you build here | One-line explanation |
|---|---|---|
| GitLab CI stages | ADO `stages:` in the YAML | Both are ordered groups of jobs |
| GitLab **dotenv artifact** | `##vso[task.setvariable variable=X;isOutput=true]` | Both pass small values (like a version number) from one stage to the next |
| Nexus Repository | `PublishPipelineArtifact` / `DownloadPipelineArtifact` | Both store a build output so CD deploys the **exact** thing CI validated |
| Harness CD | The `Deploy` stage | Both take an artifact and push it to a target environment |
| GitLab runners | `pool: vmImage: ubuntu-latest` | Both are the machines that execute pipeline steps |

> 💡 In GitLab, the dotenv version of our SetVersion step would be:
> `artifacts: reports: dotenv: build.env` after writing `BUILD_VERSION=1.0.x` into `build.env`. Downstream jobs then read `$BUILD_VERSION` automatically. Same concept, different syntax.

---

## Phase 1 — Check your local tools (5 min)

Open Terminal on your Mac and verify each tool. **Why:** failing here is cheap; failing mid-deploy is confusing.

```bash
terraform -version    # want 1.9 or newer
az --version          # Azure CLI, any recent version
git --version         # any recent version
```

If anything is missing, install with Homebrew:

```bash
brew install terraform azure-cli git
```

What each tool does in this project:
- **terraform** — reads the `.tf` files and creates the real infrastructure.
- **az** (Azure CLI) — logs you into Azure so the `azurerm` provider can authenticate as you.
- **git** — version control; pushing to `main` is what triggers the pipeline later.

---

## Phase 2 — Get your Databricks connection details (10 min)

Terraform's `databricks` provider needs two things to talk to your workspace: the **workspace URL** and a **token** that proves it's you.

### 2.1 — Workspace URL (the "host")

1. Open your workspace `dbw-dataengineering-sandbox-001` in the browser.
2. Copy the URL from the address bar **up to and including** `.azuredatabricks.net`. It looks like:
   `https://adb-1234567890123456.7.azuredatabricks.net`
3. That's your `DATABRICKS_HOST`. No trailing slash, no path after `.net`.

### 2.2 — Personal Access Token (PAT)

A PAT is a password substitute for tools and scripts. Anyone holding it can act as you in the workspace — treat it like a password.

1. In the workspace, click your **profile icon** (top right, the "Y") → **Settings**.
2. Go to **Developer** → **Access tokens** → **Manage** → **Generate new token**.
3. Comment: `terraform-poc` · Lifetime: `30` days (short lifetimes = good security habit).
4. Click **Generate** and **copy the token now** — it starts with `dapi...` and is shown only once.

> ⚠️ If the sandbox has token creation disabled, you'll see no "Generate" option. See Troubleshooting at the bottom — but in most training sandboxes this works fine.

### 2.3 — Export both as environment variables

```bash
export DATABRICKS_HOST="https://adb-XXXXXXXXXXXXXXX.X.azuredatabricks.net"
export DATABRICKS_TOKEN="dapiXXXXXXXXXXXXXXXXXXXX"
```

**What `export` does:** it sets a variable that lives only in this terminal session. The Databricks Terraform provider automatically looks for these two exact names. **Why this way:** the secret never touches a file, so it can never be accidentally committed to Git. That answers the interview question *"how do you keep secrets out of IaC code?"*

(These exports disappear when you close the terminal — that's a feature, not a bug. Re-export if you come back later.)

---

## Phase 3 — Read the Terraform code (15 min, no commands)

Open the `terraform/` folder in VSCode and read along. Understanding this is more valuable than running it.

### `main.tf` — the resources

- **`terraform { required_providers ... }`** — declares which plugins this code needs and which versions. `~> 4.0` means "any 4.x, but never 5.x" — you get bug fixes automatically without surprise breaking changes.
- **`provider "azurerm"`** — configured with `features {}` (mandatory boilerplate in 4.x) and `subscription_id = var.subscription_id`. In azurerm 4.x you must say which subscription explicitly — we pass it as a variable, never hardcoded.
- **`provider "databricks" {}`** — empty on purpose! It reads `DATABRICKS_HOST`/`DATABRICKS_TOKEN` from your environment (Phase 2).
- **`locals { common_tags = ... }`** — values computed once and reused. Tagging every resource with owner/environment/project is how real teams track cost and ownership.
- **`azurerm_resource_group "poc"`** — the folder all Azure resources live in. Name is built from variables: `rg-${var.prefix}-dbxpoc-${var.env}` → `rg-yefter-dbxpoc-dev`.
- **`random_string "suffix"`** — storage account names must be unique across **all of Azure worldwide**. Instead of guessing a free name, we generate 6 random characters. This is the standard professional pattern.
- **`azurerm_storage_account "raw"` + `azurerm_storage_container "raw_data"`** — the landing zone for raw data. `Standard` + `LRS` = cheapest possible combination.
- **`data "databricks_spark_version" "lts"`** — a **data source**: instead of creating something, it *asks* the workspace a question — "what's your latest Long-Term-Support runtime?" No hardcoded version that goes stale in six months.
- **`data "databricks_node_type" "smallest"`** — same idea: "what's your cheapest VM type?" Two great examples of avoiding hardcoding.
- **`databricks_job "sales"`** — the job. Inside its `task`: a `notebook_task` pointing at the workspace path where the pipeline will upload the notebook, and a `new_cluster` with `num_workers = 0` plus the two `spark_conf` settings = a **single-node** cluster (cheapest way to run Spark).

### `variables.tf` — the inputs

Every changeable value lives here with a `description` and (usually) a `default`. Note `subscription_id` deliberately has **no default** — Terraform refuses to run without it, which forces you to be explicit about which subscription you're touching. That's a safety pattern.

### `outputs.tf` — the results

After `apply`, Terraform prints these. The one you need is `databricks_job_id` — it goes into the pipeline later.

### `terraform.tfvars.example`

Template for your personal values. The real `terraform.tfvars` is gitignored so your subscription ID never lands on public GitHub.

---

## Phase 4 — Deploy the infrastructure (15 min)

```bash
cd terraform

# 1. Create your personal values file and edit it
cp terraform.tfvars.example terraform.tfvars
# open terraform.tfvars in VSCode and paste your subscription ID.
# Find it with:
az account show --query id -o tsv

# 2. Log into Azure (opens browser)
az login

# 3. Make sure your env vars from Phase 2 are still set
echo $DATABRICKS_HOST   # should print your workspace URL

# 4. Initialize — downloads the three providers into .terraform/
terraform init

# 5. Plan — a dry run that shows what WOULD be created. Read it!
terraform plan
# Expect: "Plan: 5 to add, 0 to change, 0 to destroy"
# (resource group, random string, storage account, container, databricks job)

# 6. Apply — actually create everything. Type "yes" when asked.
terraform apply
```

**What each command did:**
- `init` — one-time setup per folder; downloads provider plugins and creates a lock file.
- `plan` — compares your code against reality and prints the difference. In real jobs, the plan output is what gets reviewed in a pull request before anyone applies.
- `apply` — executes the plan and records what it built in `terraform.tfstate` (the **state file** — Terraform's memory of what it manages; that's why it's gitignored and, in real teams, stored in a remote backend like an Azure storage account).

### 4.1 — Save the job ID

After apply, you'll see the outputs. Copy the job ID — the pipeline needs it in Phase 6:

```bash
terraform output databricks_job_id
terraform output databricks_job_url   # open this in the browser — your job exists!
```

In the Databricks UI, check **Jobs & Pipelines** in the left sidebar: `yefter-sales-job-dev` is there. Don't run it yet — the notebook doesn't exist in the workspace until the pipeline uploads it. (A job definition is just a pointer; it doesn't validate the path at creation time.)

📸 Screenshot the apply output and the job page for `screenshots/`.

---

## Phase 5 — Push the code to GitHub (10 min)

**Why GitHub here:** the repo is your public portfolio piece, and Azure DevOps pipelines can build directly from GitHub — a very common real-world combo.

1. **Create the empty repo first** (this is the step that bites you when skipped!): go to <https://github.com/new>, name it `yefter-databricks-devops-poc`, set **Public**, and do **NOT** add a README or .gitignore (the project already has them). Click Create.

2. From the project root (the folder containing `README.md`):

```bash
git init                          # start tracking this folder
git add .                         # stage every file (gitignore filters secrets/state)
git status                        # VERIFY: no terraform.tfvars, no *.tfstate listed!
git commit -m "Initial commit: Databricks DevOps POC"
git branch -M main                # name the branch main
git remote add origin https://github.com/yefter-patino/yefter-databricks-devops-poc.git
git push -u origin main           # upload
```

**What's happening:** `init` creates the local repo, `add`+`commit` snapshot your files, `remote add` tells git where the GitHub copy lives, and `push -u` uploads and links the branches so future pushes are just `git push`.

> ✅ The `git status` check before committing is your secret-leak safety net. If you ever see `terraform.tfvars` or a `.tfstate` file listed, stop — the `.gitignore` is missing or broken.

---

## Phase 6 — Create the Azure DevOps pipeline (15 min)

1. Go to <https://dev.azure.com/yefterpatino/> and open a project (your existing **Test Project** works, or create a new one named `databricks-poc`).
2. **Pipelines → New pipeline**.
3. "Where is your code?" → **GitHub**. The first time, Azure DevOps asks to authorize access to your GitHub account — approve it (this creates the service connection between the two).
4. Select the `yefter-databricks-devops-poc` repo.
5. "Configure" → **Existing Azure Pipelines YAML file** → branch `main`, path `/pipelines/azure-pipelines.yml` → Continue.
6. **Don't click Run yet.** Click the **Variables** button (top right of the review screen) and add three variables:

   | Name | Value | Secret? |
   |---|---|---|
   | `DATABRICKS_HOST` | your workspace URL | no |
   | `DATABRICKS_TOKEN` | your `dapi...` token | **YES — check "Keep this value secret"** |
   | `DATABRICKS_JOB_ID` | the number from `terraform output databricks_job_id` | no |

   **Why the secret checkbox matters:** secret variables are encrypted, masked as `***` in all logs, and — important detail — **not** automatically passed to scripts. That's why the YAML maps them explicitly with `env:` on each step that needs them. Great interview detail.

7. Now click **Run**.

---

## Phase 7 — Watch it work (10 min)

Watch the run screen — you'll see two stages execute in order:

**Stage 1 — CI - Validate**
- *Check Python syntax* — `py_compile` parses the notebook; a typo fails the pipeline here, before anything touches Databricks. That's the entire point of CI: fail fast, fail cheap.
- *Validate Terraform code* — `fmt -check` enforces formatting, `validate` checks the code is internally consistent.
- *Create build version* — emits `1.0.<BuildId>` as an **output variable** (the dotenv equivalent).
- *Publish notebook artifact* — after the run, click the **"1 published"** artifact link on the run summary to see it. This is your "Nexus".

**Stage 2 — CD - Deploy to Databricks**
- Downloads the artifact (note: `checkout: none` — we deploy what CI validated, not a fresh copy of the repo).
- Installs the Databricks CLI.
- *Upload notebook* — look for `Deploying build version: 1.0.xxx` in the log: that value traveled across stages 🎉
- *Trigger the Databricks job*.

**Now verify in Databricks:**
1. **Workspace → Users → yefter.patino@... ** — a new folder `yefter-databricks-poc` exists with the `sales_data_processing` notebook inside. Your previously empty folder is empty no more.
2. **Jobs & Pipelines → yefter-sales-job-dev → Runs** — a run is in progress. First run takes ~5–8 minutes (most of it is the single-node cluster being created).
3. When it's green, open the run and read the output: raw rows, rows removed, the revenue-by-region table, and the success banner.

📸 Screenshot the green pipeline, the artifact, the job run output → `screenshots/`.

---

## Phase 8 — The live demo loop (5 min, the fun part)

This is the moment that proves CI/CD end to end — same pattern as your capstone demo:

```bash
# 1. Edit the notebook — e.g. add a new sales row in notebooks/sales_data_processing.py
# 2. Then:
git add notebooks/sales_data_processing.py
git commit -m "Add new sales record"
git push
```

The push to `main` triggers the pipeline automatically → CI validates → CD deploys the updated notebook → the job runs with the new data. You changed code on your laptop and production-style infrastructure reacted with **zero manual steps**. That sentence is your interview demo.

---

## Phase 9 — Clean up (5 min)

```bash
cd terraform
terraform destroy        # type "yes" — deletes the RG, storage, and the job
```

Then revoke the PAT (Databricks → Settings → Developer → Access tokens → trash icon). The GitHub repo and the pipeline definition cost nothing — keep them as portfolio.

**Cost recap:** storage account ≈ pennies; the job cluster only existed during runs (a few minutes of the smallest VM, likely under $1 total). Destroying when done is the FinOps habit that backs your "35% cloud cost reduction" story.

---

## Troubleshooting

- **"Generate new token" missing in Databricks** → token creation is disabled in the sandbox. Ask the admin to enable PATs for your user, or deploy your own free-tier workspace in your AzureTraining subscription and point `DATABRICKS_HOST` there.
- **Job run fails with cluster/permission error** → the sandbox may restrict cluster creation via policies. Check **Compute → Policies**; if there's a policy you're allowed to use, add `policy_id = "<id>"` inside the `new_cluster` block in `main.tf` and re-apply.
- **`terraform apply` says storage name taken** → extremely unlikely thanks to the random suffix. If it happens, run `terraform apply -replace=random_string.suffix` to roll a new suffix and retry.
- **`terraform fmt -check` fails the pipeline** → run `terraform fmt` locally (no `-check`) to auto-fix formatting, commit, push.
- **First pipeline run asks for parallelism / hosted agent grant** → your org already runs pipelines, so this shouldn't appear; if it does, request the free grant at <https://aka.ms/azpipelines-parallelism-request>.
- **`databricks jobs run-now` step seems slow** → it may wait while the cluster spins up; that's normal for the first run.
- **Push rejected by GitHub** → the repo probably doesn't exist yet. Create it at github.com/new first (no README), then push again.

---

## How to talk about this POC in interviews

Frame it honestly as a **personal proof of concept** (not production work):

> "To go deeper on the Terraform-plus-Databricks combination, I built a POC: Terraform provisions both Azure resources and the Databricks job itself using the two providers together, and a multi-stage pipeline handles CI — syntax checks, terraform validate, artifact publishing — and CD — deploying the notebook and triggering the job. I built it on Azure DevOps, and the pattern maps one-to-one to your GitLab-plus-Harness stack: GitLab stages are ADO stages, a dotenv artifact is an output variable, Nexus is the pipeline artifact feed, and Harness is my deploy stage."

Strong follow-up details you can now speak to from experience:
- Why secrets live in environment variables / secret pipeline variables, never in `.tf` files or YAML.
- Why CD deploys the **artifact** instead of re-checking-out the repo (immutability: deploy exactly what was validated).
- Why data sources (`databricks_spark_version`, `databricks_node_type`) beat hardcoded versions.
- Why job clusters (ephemeral, per-run) beat all-purpose clusters for scheduled workloads — cost.
- What the state file is and why teams use remote backends.
