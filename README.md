# Robert Buruca – cloud résumé site

A personal résumé site that is also a working cloud and security project:
static pages on S3 behind CloudFront, protected by AWS WAF, DNSSEC and a strict
Content Security Policy, with a small serverless visitor counter. Everything is
Terraform, deployed by GitHub Actions with OIDC (no stored AWS keys).

![How this site runs](docs/architecture.svg)

```mermaid
flowchart LR
  V[Visitor] --> R53[Route 53<br/>DNSSEC]
  R53 --> CF[CloudFront<br/>ACM TLS, security headers]
  WAF[AWS WAF<br/>rate limits, managed rules] --- CF
  CF -->|/| S3[(S3, private<br/>OAC only)]
  CF -->|/api/*| APIGW[API Gateway<br/>throttled]
  APIGW --> L[Lambda<br/>origin-secret check] --> DDB[(DynamoDB)]
  GH[GitHub repo] --> GA[GitHub Actions<br/>fmt, validate, Checkov, plan]
  GA -->|OIDC| IAM[IAM deploy role] --> TF[terraform apply<br/>S3 sync, invalidation]
```

## What protects it

| Threat | Control |
|---|---|
| Someone sends email "from" your domain | `v=spf1 -all`, DMARC `p=reject`, null MX, null DKIM |
| Forged DNS answers send people to a fake copy | DNSSEC with a KMS-backed key-signing key and DS record at the registrar |
| A rogue certificate for your domain | CAA allows only Amazon's CA and no wildcards |
| Look-alike pages framing or scripting yours | CSP (`default-src 'none'`, no inline script), `frame-ancestors 'none'`, X-Frame-Options DENY |
| Downgrade to HTTP | HSTS 2 years with `includeSubDomains; preload`, TLS 1.2+ only |
| Direct access to the bucket or API | S3 Block Public Access + Origin Access Control; Lambda rejects requests without CloudFront's secret header |
| Bots, scrapers, counter abuse | WAF rate limits (60 per 5 min on `/api`, 1,000 overall), AWS IP reputation, common and known-bad-input rule sets, API Gateway throttling |
| Leaked CI credentials | No AWS keys anywhere: GitHub OIDC; PRs get read-only; deploy only from `main` through the `production` environment; CI roles can't edit themselves |
| Impersonation | `rel="me"` and schema.org `sameAs` links to your LinkedIn and GitHub; add this domain to both profiles so they point back |
| Surprise bills | AWS Budgets alert at 80% forecast and 100% actual of $5 |

## Cost

- Domain: robertburuca.io, registered through Route 53 (about $71 a year for .io).
- CloudFront flat-rate **Free** plan: $0 a month. It includes the WAF, DDoS protection, the certificate and Route 53 DNS, within 1M requests and 100 GB a month.
- DNSSEC signing key in KMS: about $1 a month (billed outside the flat-rate plan).
- Lambda, API Gateway and DynamoDB at this traffic: a few cents a month at most.

Without the flat-rate plan, WAF alone would be roughly $9 a month (web ACL plus rules), so subscribe to the Free plan after the first deploy.

## Set it up

You do steps 1 to 3 yourself; they buy things or create accounts.

1. **AWS account.** Create one on the paid plan (CloudFront's flat-rate plans don't work on AWS Free Tier accounts). Turn on MFA for the root user, set up IAM Identity Center with an admin user for yourself, and stop using root.
2. **Domain.** Register it in Route 53 Domains (simplest: DNSSEC DS records can then be set by Terraform). Route 53 creates a hosted zone automatically; note its ID for step 6.
3. **GitHub repo.** Create a private repo and push this folder to it. Add an environment called `production` with yourself as required reviewer, and protect `main` (require pull requests).
4. **Bootstrap (once, from your machine):**
   ```bash
   aws sso login
   cd infra/bootstrap
   cp terraform.tfvars.example terraform.tfvars   # set github_repo, the two GitHub IDs and your budget email
   terraform init && terraform apply
   ```
   Keep the local `terraform.tfstate` from this step somewhere safe (it isn't committed).
5. **GitHub repository variables** (Settings > Secrets and variables > Actions > Variables):
   `AWS_PLAN_ROLE_ARN`, `AWS_DEPLOY_ROLE_ARN`, `TF_STATE_BUCKET` (from the bootstrap outputs),
   `SITE_DOMAIN` (e.g. `robertburuca.io`), `LINKEDIN_URL` (`https://www.linkedin.com/in/robert-buruca/`), `GH_PROFILE_URL` (`https://github.com/R0B24`; GitHub doesn't allow variable names starting with GITHUB_),
   and optionally `GOOGLE_SITE_VERIFICATION`. If the domain is registered outside Route 53, set `DOMAIN_REGISTERED_IN_ROUTE53` to `false`.
6. **Import the hosted zone Route 53 made for you** so Terraform doesn't create a second one:
   ```bash
   cd infra
   terraform init -backend-config="bucket=<TF_STATE_BUCKET>"
   terraform import -var domain_name=<your domain> aws_route53_zone.main <ZONE_ID>
   ```
7. **Deploy.** Merge to `main`, approve the `production` deployment, and the pipeline applies Terraform, builds the site and uploads it.
8. **After the first deploy:**
   - In the CloudFront console, subscribe the distribution to the **Free** flat-rate plan.
   - Add the site's address to your LinkedIn profile (Contact info and Featured) and your GitHub profile, so the identity links go both ways.
   - Verify the domain in Google Search Console (DNS TXT via `GOOGLE_SITE_VERIFICATION`) and submit `sitemap.xml`.
   - Once everything has run cleanly for a few weeks, submit the domain at hstspreload.org.

## Editing content

- Résumé text: `site/index.html`.
- Projects and hobbies: `site/assets/data/projects.json`. Entries with `"draft": true` stay hidden.
- Placeholders such as `__SITE_DOMAIN__` are filled in by `scripts/render.py` at build time.

Preview locally:

```bash
SITE_DOMAIN=localhost.test LINKEDIN_URL=https://www.linkedin.com/in/you GH_PROFILE_URL=https://github.com/you python3 scripts/render.py
python3 -m http.server -d dist 8080
```

(The visitor counter shows "unavailable" locally; it only works behind CloudFront.)

## Layout

```
site/                 pages, CSS, JS, project data, security.txt
scripts/render.py     fills placeholders, inlines the diagram, writes dist/
infra/bootstrap/      one-time: state bucket, GitHub OIDC roles, budget, guardrails
infra/*.tf            S3, CloudFront, WAF, ACM, Route 53 + DNSSEC, visitor-counter API
infra/functions/      CloudFront Function (www redirect, clean URLs)
infra/lambda/         visitor counter
.github/workflows/    lint, Checkov scan, plan on PRs, apply + publish on main
docs/architecture.svg the diagram
```
