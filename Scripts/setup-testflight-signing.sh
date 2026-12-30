#!/bin/bash
# TestFlight 用の証明書 2 つとプロファイルを作り、GitHub の Secrets に入れる。
# リポジトリ管理者が、初回と年 1 回の期限切れのときに手元で実行する。
# 使い方: bash Scripts/setup-testflight-signing.sh
# 前提: asc（https://asccli.sh）と gh にサインイン済みであること。
# 秘密鍵は一時フォルダで作って Secrets に送り、手元には残さない。今ある証明書は取り消さない。
set -euo pipefail

REPO="Tokfuel/Tokfuel"
BUNDLE_ID="com.akidon0000.tokfuel"
umask 077
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

gh auth status >/dev/null
BUNDLE="$(asc bundle-ids list --paginate --output json \
  | jq -er --arg id "$BUNDLE_ID" '.data[] | select(.attributes.identifier == $id) | .id')"

# 同じ種類の証明書は 2 枚まで。途中で止まると鍵の無い証明書が残るので、作る前に確かめる。
for TYPE in MAC_APP_DISTRIBUTION MAC_INSTALLER_DISTRIBUTION; do
  CERTS="$(asc certificates list --certificate-type "$TYPE" --paginate --output json)"
  if [ "$(jq '.data | length' <<< "$CERTS")" -ge 2 ]; then
    echo "$TYPE が上限の 2 枚ある。使っていないものを取り消してから、もう一度実行する:" >&2
    jq -r '.data[] | "  asc certificates revoke --id \(.id) --confirm  # 期限 \(.attributes.expirationDate)"' <<< "$CERTS" >&2
    exit 1
  fi
done

PASSWORD="$(/usr/bin/openssl rand -hex 24)"
export PASSWORD
# $1: 証明書の種類 $2: ファイル名
make_p12() {
  asc certificates create --certificate-type "$1" --generate-csr --common-name "Tokfuel CI" \
    --key-out "$TMP/$2.key" --csr-out "$TMP/$2.csr" --output json > "$TMP/$2.json"
  jq -er '.data.attributes.certificateContent' "$TMP/$2.json" | base64 --decode > "$TMP/$2.cer"
  /usr/bin/openssl x509 -inform DER -in "$TMP/$2.cer" -out "$TMP/$2.pem"
  /usr/bin/openssl pkcs12 -export -inkey "$TMP/$2.key" -in "$TMP/$2.pem" \
    -out "$TMP/$2.p12" -passout env:PASSWORD
  echo "作った: $1（期限 $(jq -r '.data.attributes.expirationDate' "$TMP/$2.json")）"
}
make_p12 MAC_APP_DISTRIBUTION app
make_p12 MAC_INSTALLER_DISTRIBUTION installer

asc profiles create --name "Tokfuel TestFlight $(date +%Y%m%d%H%M)" --profile-type MAC_APP_STORE \
  --bundle "$BUNDLE" --certificate "$(jq -er '.data.id' "$TMP/app.json")" --output json \
  | jq -er '.data.attributes.profileContent' > "$TMP/profile.b64"

base64 -i "$TMP/app.p12" | gh secret set MAS_APP_P12 --repo "$REPO"
base64 -i "$TMP/installer.p12" | gh secret set MAS_INSTALLER_P12 --repo "$REPO"
printf %s "$PASSWORD" | gh secret set MAS_P12_PASSWORD --repo "$REPO"
gh secret set MAS_PROVISIONING_PROFILE --repo "$REPO" < "$TMP/profile.b64"
echo "Secrets に入れた。次は main へのマージか、Actions の TestFlight → Run workflow で配布される"
