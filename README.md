# sv-inv

サーバーのハードウェア・構成情報を1コマンドで集め、Obsidian 用の Markdown（frontmatter 付き）で出力するスクリプト。

| 対象 | スクリプト |
|---|---|
| Proxmox VE / Proxmox Backup Server / Debian | `proxmox/collect.sh` |
| Windows 10 / 11 / Server（PowerShell 5.1・7） | `windows/collect.ps1` |

## 使い方

結果は画面に出るだけ（ファイル保存・クリップボードへのコピーはしない）。コンソールからコピーして Obsidian に貼る。

### Proxmox（root で実行）

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/MukyouKano/sv-inv/main/proxmox/collect.sh)"
```

### Windows（管理者 PowerShell）

```powershell
iex ([Text.Encoding]::UTF8.GetString((iwr -useb https://raw.githubusercontent.com/MukyouKano/sv-inv/main/windows/collect.ps1).RawContentStream.ToArray()).TrimStart([char]0xFEFF))
```

PowerShell 5.1 の `irm | iex` は日本語が文字化けするため、UTF-8 として明示的に読み込んでいる。

## 出力内容

Obsidian のサーバーノートテンプレートと同じ構成で出力する。自動で埋まる項目:

- frontmatter: hostname / os / model
- 概要: 稼働VM/CT、クラスタ、バックアップ先（PBS ストレージ）
- ハードウェア: OS、機種・S/N、マザーボード・S/N、BIOS、CPU、RAM（スロット別の型番・S/N・空き）、GPU
- ストレージ: 型番・容量・S/N・接続・用途、ZFS / LVM 構成
- 拡張スロット: 空き / 使用中、搭載デバイスのチップ（Proxmox のみ）
- ネットワーク: IF・最大速度・チップ・MAC・IP・ブリッジ、Tailscale IP
- ソフトウェア / BIOS設定: バージョン、カーネル、WoL、VT-x / VT-d、Secure Boot

role・location・PSU・消費電力・スイッチポートなどは空欄のまま出るので手で記入する。

## 注意

- 出力には**シリアル番号と MAC アドレス**が含まれる。Issue などに貼らないこと。
- `.sh` は LF、`.ps1` は CRLF + BOM で保存すること（`.gitattributes` で固定済み）。
