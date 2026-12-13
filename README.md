# sv-inv

サーバーのハードウェア・構成情報を1コマンドで集め、Obsidian 用の Markdown（frontmatter 付き）で出力するスクリプト。

| 対象 | スクリプト |
|---|---|
| Proxmox VE / Proxmox Backup Server / Debian | `proxmox/collect.sh` |
| Windows 10 / 11 / Server（PowerShell 5.1・7） | `windows/collect.ps1` |

## 使い方

### Proxmox（root で実行）

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/MukyouKano/sv-inv/main/proxmox/collect.sh)"
```

- 画面に Markdown を出力し、カレントディレクトリに `<ホスト名>.md` を保存する。
- オプション（環境変数）:

```bash
OUT_DIR=/root SHOW_GLOBAL_IP=1 ISP=eo bash -c "$(curl -fsSL https://raw.githubusercontent.com/MukyouKano/sv-inv/main/proxmox/collect.sh)"
```

| 変数 | 内容 | 既定 |
|---|---|---|
| `OUT_DIR` | 保存先ディレクトリ | カレントディレクトリ |
| `NO_SAVE=1` | 保存せず画面出力のみ | 保存する |
| `SHOW_GLOBAL_IP=1` | グローバルIPを取得して記載 | 伏せ字 |
| `ISP` | グローバルIPの後ろに付ける回線名 | なし |

### Windows（管理者 PowerShell 推奨）

```powershell
iex ([Text.Encoding]::UTF8.GetString((iwr -useb https://raw.githubusercontent.com/MukyouKano/sv-inv/main/windows/collect.ps1).RawContentStream.ToArray()).TrimStart([char]0xFEFF))
```

- 画面に出力し、**クリップボードにコピー**し、デスクトップに `<コンピューター名>.md` を保存する。
- 文字化けを防ぐため、`irm | iex` ではなく UTF-8 として明示的に読み込んでいる。
- オプション（環境変数。実行前に設定）:

```powershell
$env:SVINV_OUT = 'C:\Obsidian\02-knowledge\Computer\Server'   # 保存先
$env:SVINV_NOSAVE = '1'      # 保存しない
$env:SVINV_GLOBALIP = '1'    # グローバルIPを記載
$env:SVINV_ISP = 'eo'        # 回線名
```

## 収集する項目

| 区分 | 内容 |
|---|---|
| 基本 | 機種・シリアル、マザーボード型番・Rev・シリアル、BIOS バージョン・日付 |
| CPU / RAM | CPU 型番・コア/スレッド数、DIMM ごとのスロット・容量・規格・速度・メーカー・型番・シリアル、空きスロット、最大搭載量 |
| GPU | 型番（Windows はドライバのバージョンも） |
| ストレージ | 型番・容量・シリアル・接続（SATA ポート / NVMe / USB）・SMART 状態・稼働時間・用途（ZFS プール / LVM / マウント先 / ドライブ文字） |
| 拡張スロット | スロット名・空き/使用中・搭載デバイス（Proxmox のみ自動）、PCI デバイス一覧 |
| ネットワーク | IF 名・最大速度・リンク速度・チップ・ドライバ・MAC・IP・ブリッジ・WoL、ゲートウェイ / DNS、Tailscale IP |
| ソフトウェア | PVE / PBS / OS バージョン、カーネル、稼働時間、クラスタ、HA、pvesm ストレージ、ZFS プール、VM / CT 一覧、PBS データストア、Hyper-V VM、WSL |
| BIOS | ブートモード、Secure Boot、VT-x、VT-d / IOMMU（Linux のみ）、TPM |

電源の型番・消費電力・設置場所・購入情報などは自動では取れないため、空欄のまま出力される。

## 注意

- 出力には**シリアル番号と MAC アドレス**が含まれる。公開リポジトリの Issue などに貼らないこと。
- 再実行すると同名ファイルを上書きする。Obsidian 側で手入力した項目（role / location など）は、差分を見てマージすること。
- `.sh` は LF、`.ps1` は CRLF + BOM で保存すること（`.gitattributes` で固定済み）。
