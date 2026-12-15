# git-push-scan — セキュリティスキャンキット

> A small, ready-to-use security scanning kit: Gitleaks (secret scanning, with extra rules for key formats the defaults miss) and Trivy (vulnerability + IaC misconfig scanning), pinned, checksum-verified, and pre-tuned so the scans actually gate your push/CI. Works the same locally, in a git hook, and in GitHub Actions.

日常の開発で起きがちな2種類の事故を、push の前と CI で止めるための小さなキットです。

1. **秘密情報の混入** — API キーやトークン、秘密鍵がコミットされて push される事故（Gitleaks）
2. **既知の脆弱性と IaC の設定ミス** — 古い依存ライブラリや Dockerfile のミスコンフィグの見落とし（Trivy）

道具の本体は改造していません。このキットの中身は「版固定＋チェックサム照合つきの取得スクリプト」「実測で調整した設定ファイル」「薄いラッパースクリプト」「git フックと GitHub Actions のサンプル」「AI エージェント向けの手順書（SKILL.md）」です。設定の調整値はすべて実際にツールを動かして検証したものです（検証で分かった「ハマりどころ」を下に明記しています）。

## クイックスタート

```sh
# 1. ツールを取得（公式 GitHub Release から、sha256 照合つき）
./install.sh

# 2. push の前に秘密スキャン（対象が git リポジトリなら履歴まで見る）
scripts/scan-before-push.sh /path/to/your-repo
echo $?   # 0 = 検出なし / 1 = 検出あり（またはエラー）

# 3. 依存と IaC のスキャン（初回だけ DB 取得つきで実行）
scripts/run-trivy.sh --update-db /path/to/your-repo
#    以後の通常回はキャッシュした DB で数秒で終わる
scripts/run-trivy.sh /path/to/your-repo
```

対応環境: Linux x86_64 / arm64、macOS x86_64 / arm64。それ以外では install.sh が理由を表示して止まります。

### git フックとして使う

```sh
cp hooks/pre-push /path/to/your-repo/.git/hooks/pre-push
chmod +x /path/to/your-repo/.git/hooks/pre-push
export GIT_PUSH_SCAN_HOME=/path/to/git-push-scan   # キットの置き場所
```

push のたびに秘密スキャンが走り、検出があれば push が止まります。キットが見つからない場合も、スキャンを黙って飛ばさず push を止める（fail-closed）動作にしています。

### GitHub Actions で使う

`.github/workflows/security-scan.yml` は叩き台です。自分のリポジトリへ `config/` と一緒にコピーして使ってください。CI は push の**後**にしか動かないので、秘密が push された時点で履歴には残ります。Actions は「フックの入れ忘れを拾う二重の網」と「Trivy の定期スキャン（DB 更新つき）」の位置づけで、push 前スキャンの代わりにはなりません。

## 収録物

| パス | 内容 |
|---|---|
| `install.sh` | Gitleaks v8.30.1 / Trivy v0.77.0 を公式 Release から取得し、公式チェックサムで照合して `bin/` に置く。冪等 |
| `config/gitleaks.toml` | Gitleaks 設定。上流デフォルト（222ルール）を extend し、デフォルトに無い鍵種別のカスタムルール7件を追加 |
| `config/trivy.yaml` | Trivy 設定（グループ化形式）。スキャナ vuln+misconfig、severity HIGH/CRITICAL、exit-code 1、通常回は DB 更新なし |
| `config/trivyignore.example` | `.trivyignore` の書き方見本（理由コメント＋見直し期限が必須という運用ルールつき） |
| `scripts/scan-before-push.sh` | Gitleaks ラッパー。常時 `--redact`、JSON レポート、終了コード伝播、baseline 対応 |
| `scripts/run-trivy.sh` | Trivy ラッパー。通常回と `--update-db`（DB 更新回）を分離 |
| `hooks/pre-push` | git pre-push フックのサンプル |
| `.github/workflows/security-scan.yml` | CI の叩き台ワークフロー |
| `SKILL.md` | AI エージェント向け手順書（導入・実行・結果の読み方・誤検出の扱い・禁止事項） |

## カスタムルールについて（Gitleaks）

上流デフォルトの実物を確認したうえで、デフォルトに無い（または片手落ちの）鍵種別だけを足しています。各ルールの形式根拠は `config/gitleaks.toml` のコメントに書いてあります。

- 追加: OpenRouter、Tailscale、Google OAuth クライアントシークレット（GOCSPX-）、Vercel（新形式）、Notion（旧形式 `secret_`）
- 暫定追加: Modal（接頭辞のみ公式確認でき、本体形式が未公開のため「接頭辞＋長め＋エントロピー」の暫定ルール。完全なカバーとは言いません）
- あえて未対応: Vercel の旧形式（接頭辞なし24文字）など、汎用すぎてハッシュや nonce と衝突する形状は、誤検出が増えるため入れていません

## ハマりどころ（実測で分かった注意点）

- **Trivy は検出しても既定では exit 0**。CI やフックで止めるには `exit-code` の明示が必須です（このキットの設定には入れてあります）。
- **Trivy の設定ファイルはグループ化形式で書く**。`scanners:` のような平たいトップレベルキーは、エラーもなく**黙って無視**されます（実測: secret スキャンが切れず、misconfig も有効になりませんでした）。`scan.scanners`、`db.skip-update` のように書いてください。
- **Trivy の設定ファイルでは `cache.dir` の環境変数展開が効きません**（`${VAR}` がそのまま解釈されて DB を見つけられませんでした）。このキットではラッパーが `--cache-dir` で渡しています。
- **Trivy の DB は約1.9GB** あります。通常回で毎回取得するのは無駄なので、`--update-db` の回（週1回目安）だけ更新し、通常回はキャッシュを使う構成にしています。更新に失敗しても通常回は古い DB で動きますが、その結果は「古い DB 前提」と明記して読んでください。
- **Trivy の既定 fs スキャンは Dockerfile のミスコンフィグを見ません**。`misconfig` スキャナの有効化が必要です（設定に入れてあります）。
- **`.trivyignore` では misconfig の検出は消えません**（v0.77 で実測）。vendored なツリー（`.venv`、`node_modules`）が原因なら `scan.skip-dirs` で対象から外すのが本筋で、ignore は理由＋見直し期限つきの予備手段です。
- **Gitleaks のレポートは `--redact` なしだと秘密の値そのものが平文で書かれます**。レポート自体が秘密の集積になるので、このキットのラッパーは常時 `--redact` を付けます。レポートファイルはリポジトリにコミットしないでください。
- **Gitleaks のデフォルトルールは形式に厳密**です。鍵の形式が提供元の正式形式から外れていると検出されないことがあります（実測で、形式を崩したダミーは複数種別で未検出でした）。「検出ゼロ」は証拠であって保証ではありません。
- Gitleaks の設定に**空の `[allowlist]` 節を書くと読み込みエラーで落ちます**（実測）。allowlist は中身ができてから足してください。

## 動作環境・前提

- bash、curl、tar、sha256sum（または shasum）、git
- Trivy の DB 取得と更新にはネットワーク接続が必要です（通常回は不要）
- Windows は対象外です（WSL 上の Linux としては動作するはずですが未検証）

## ライセンス

このキット自体（設定、スクリプト、ドキュメント）は MIT License です（`LICENSE` を参照）。

同梱していない各ツールのライセンスはそれぞれのプロジェクトに従います。install.sh は公式配布物を取得するだけです。

- Gitleaks — MIT License — https://github.com/gitleaks/gitleaks
- Trivy — Apache License 2.0 — https://github.com/aquasecurity/trivy

なお GitHub Actions で Gitleaks を回す場合、このキットは公式 Action ではなく CLI を直接取得する方式にしています。公式 Action は本体とは別ライセンスで、組織所有リポジトリではライセンスキーが必要になるためです（個人リポジトリでの利用条件は公式の案内を確認してください）。
