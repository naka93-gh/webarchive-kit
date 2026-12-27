# webarchive-kit

Safariの`.webarchive`を調査・展開する、Swift製のライブラリとCLI。

## 構成

- `Sources/WebArchiveKit`: 読み込み、種類の判定、展開。画面への出力はしない
- `Sources/webarchive`: 引数の解釈と表示だけを行うCLI

## 検証コマンド

- コード変更後は`make test`を実行すること

## 守ること

- 有効・無効の判定は、WebKitの`LegacyWebArchive.cpp`に合わせること
- 全体が無効になる問題は`InvalidArchiveError`をスローし、一部だけが失われる問題は`warnings`に追加して読み込みを続けること
- リソースは元のバイト列のまま保存すること
- アーカイブ内のURLは信用しない。展開先のパスは必ず`ExtractionPathAllocator`で割り当て、展開先の外への書き込みと既存ファイルの上書きを防ぐこと
- 絞り込んで展開しても、各リソースのパスは全展開のときと同じにすること
- コマンドやオプションを変えたら、`main.swift`の`usage`も更新すること

## テスト

- Swift Testingを使い、テスト名は日本語で書くこと
- 入力データは`Fixtures.swift`の関数で生成する。実際の`.webarchive`は閲覧内容を含むため、commitしないこと
