set lazy
set positional-arguments
set quiet
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']

BUCKETS := 'postgres kopiur zot'
AWS_ENDPOINT_URL := env_var_or_default('AWS_ENDPOINT_URL', 'http://localhost:9000')

[private]
default:
  @just --list {{module_path()}}

[doc('Get 1password secrets')]
[script]
_op_get_secret item field:
  retries=5
  for (( count=1; count<=retries; count++ )); do
    if result=$(op item get "{{item}}" --fields "{{field}}" --reveal 2>/dev/null) && [[ -n "$result" ]]; then
      echo "$result"
      exit 0
    fi
    if [[ $count -lt $retries ]]; then
      echo "⚠️  [attempt ${count}/${retries}] failed to fetch {{field}} from {{item}}, retrying in 2s..." >&2
      sleep 2
    fi
  done
  echo "❌ failed to retrieve {{field}} from {{item}} after ${retries} attempts" >&2
  exit 1

[doc('Init/Reset Garage'), no-exit-message]
[script]
garage mode:
  for BUCKET in {{BUCKETS}}; do
    if [ "{{mode}}" = "init" ]; then
      echo "🔐 Fetching credentials for ${BUCKET}..."
      access_key=$(just infra _op_get_secret "garage" "${BUCKET}_access_key")
      secret_key=$(just infra _op_get_secret "garage" "${BUCKET}_secret_key")
      : "${access_key:?Access key is empty}"
      : "${secret_key:?Secret key is empty}"
      echo "🚀 Initializing bucket: ${BUCKET}"
      garage bucket create "${BUCKET}" || true
      garage key import "$access_key" "$secret_key" -n "${BUCKET}" --yes
      garage bucket allow --read --write "${BUCKET}" --key "${BUCKET}"
      echo "✅ Created bucket: ${BUCKET}"
    elif [ "{{mode}}" = "reset" ]; then
      garage bucket delete "${BUCKET}" || echo "⚠️ Bucket ${BUCKET} not found or already deleted"
      echo "🗑️ Deleted bucket: ${BUCKET}"
    else
      echo "❌ Unknown mode: {{mode}}"
      exit 1
    fi
  done

[doc('Init/Reset Versity S3 Gateway'), no-exit-message]
[script]
versity mode:
  aws_error_is() {
    local diagnostic=$1 operation=$2 code=$3
    local prefix='^[[:space:]]*(aws: \[ERROR\]: )?'
    local summary="(An error occurred \(${code}\)|A client error \(${code}\) occurred)"
    local suffix='( \(reached max retries: [0-9]+\))?:'
    [[ "$diagnostic" =~ $prefix$summary" when calling the $operation operation"$suffix ]]
  }

  endpoint="{{AWS_ENDPOINT_URL}}"
  echo "🔐 Fetching Admin Credentials..."
  AWS_ACCESS_KEY_ID=$(just infra _op_get_secret "app-user" "admin_user")
  AWS_SECRET_ACCESS_KEY=$(just infra _op_get_secret "app-user" "admin_pass")
  : "${AWS_ACCESS_KEY_ID:?AWS Access Key ID is missing}"
  : "${AWS_SECRET_ACCESS_KEY:?AWS Secret Key is missing}"
  export AWS_ACCESS_KEY_ID
  export AWS_SECRET_ACCESS_KEY
  for BUCKET in {{BUCKETS}}; do
    if [ "{{mode}}" = "init" ]; then
      if result=$(aws --endpoint-url "$endpoint" s3api head-bucket --bucket "${BUCKET}" 2>&1 >/dev/null); then
        echo "ℹ️ Bucket ${BUCKET} already exists. Skipping."
      else
        status=$?
        if ! aws_error_is "$result" HeadBucket 404; then
          printf '%s\n' "$result" >&2
          exit "$status"
        fi
        echo "🚀 Creating bucket: ${BUCKET}"
        aws --endpoint-url "$endpoint" s3api create-bucket --bucket "${BUCKET}"
        echo "✅ Created bucket: ${BUCKET}"
      fi
    elif [ "{{mode}}" = "reset" ]; then
      echo "🗑️ Deleting bucket: ${BUCKET}"
      if result=$(aws --endpoint-url "$endpoint" s3api delete-bucket --bucket "${BUCKET}" 2>&1 >/dev/null); then
        continue
      else
        status=$?
        if ! aws_error_is "$result" DeleteBucket NoSuchBucket; then
          printf '%s\n' "$result" >&2
          exit "$status"
        fi
        echo "ℹ️ Bucket ${BUCKET} already absent. Skipping."
      fi
    else
      echo "❌ Unknown mode: {{mode}}"
      exit 1
    fi
  done
