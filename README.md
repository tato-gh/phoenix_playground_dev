# PhoenixPlaygroundDev

[Phoenix Playground](https://github.com/phoenix-playground/phoenix_playground) 用ファイルをブラウザで操作しながら、Codex に変更を頼めます。画面上の要素を選んで「このボタンを押すと何が起きる？」と質問したり、「押すと 2 ずつ増えるようにして」と変更したりできます。

> [!WARNING]
> Phoenix Playground の公式プロジェクトではありません。
> ローカルでの実験用です。生成された Elixir コードは、phoenix_playground用ファイルに上書き保存されます。つまり、確認なしで実行ユーザー(phoenix_playgroundとして)の権限でコンパイル・実行されます。

## Quick Start

Elixir 1.18 以降、Hex、Git、ログイン済みの Codex CLI が必要です。ターミナルで `codex` を起動できることを確認してください。

次の内容を作業場所に `demo.exs` として保存します。

```elixir
Mix.install([
  {:phoenix_playground, "== 0.1.9"},
  {:phoenix_playground_dev, github: "tato-gh/phoenix_playground_dev"}
])

defmodule MyApp do
  use Phoenix.LiveView

  def mount(_, _, socket), do: {:ok, socket}

  def render(assigns) do
    ~H"""
    <main id="canvas"></main>
    """
  end
end

PhoenixPlaygroundDev.start(live: MyApp)
```

```sh
elixir demo.exs
```

1. [http://127.0.0.1:4055/](http://127.0.0.1:4055/) を開きます。最初は白紙です。
2. 右上の ✦ から「数字と、押すと 1 増えるボタンを作って」と送信します（Ctrl+Enter でも送信できます）。変更が保存されるとプレビューが更新されます。
3. 入力欄にフォーカスすると Inspect がオンになります。ボタンを選んで次の変更を頼めます。ボタン自体を操作するときは Esc で Inspect を解除します。

[プレビューだけを開く](http://127.0.0.1:4055/preview)こともできます。プレビューの URL は `/` ではなく `/preview` なので、`push_patch` などで `/` に移動する処理は、Phoenix Playground で直接起動したときと動作が変わります。

「直前の変更を戻す」は同じタブで 1 回分だけ使えます。ページ全体を再読み込みしたときや、スリープなどで接続が切れたときは、会話と Undo 履歴は消えます。保存済みの変更は残ります。実行済みの処理による副作用は取り消せません。

編集されるのは `live:` に指定したモジュールだけです。同じファイルにある他のモジュールは、変更されず、Codex にも自動では渡りません。起動中に `.exs` を直接編集した場合は、スクリプトを再起動してください。

変更後のプレビューで実行時エラーが起きると、パネルに表示されます。変更は保存されたままなので、「直前の変更を戻す」で戻すか、「直して」と頼んでください。次の依頼でエラーの内容も Codex に渡ります。

Codex の応答が 5 分以内に完了しない場合は打ち切ります（`timeout:` で変更できます）。次の送信で再接続しますが、それまでの会話は Codex に引き継がれません。

## 起動オプション

| オプション | 既定値 | 内容 |
| --- | --- | --- |
| `live:` | 必須 | 編集する LiveView モジュール |
| `port:` | `4055` | 待ち受けるポート。`127.0.0.1` でのみ待ち受けます |
| `open_browser:` | `false` | `true` にすると起動時にブラウザを開きます |
| `timeout:` | `300_000` | Codex の応答を待つ時間（ミリ秒） |
| `instructions:` | `""` | [アプリ固有の指示](#アプリ固有の指示) |

## 更新

`Mix.install` は取得した依存をキャッシュします。GitHub の最新版を取得し直すには、次のように起動します。

```sh
MIX_INSTALL_FORCE=true elixir demo.exs
```

`phoenix_playground` は内部の実装にも依存しているため、動作を確認した 0.1.9 に固定しています。

## アプリ固有の指示

追加の指示を指定する場合は、最後の起動行を置き換えます。

```elixir
PhoenixPlaygroundDev.start(
  live: MyApp,
  instructions: """
  画面のラベルは日本語にしてください。
  スマートフォンの縦画面で片手で操作できる配置にしてください。
  """
)
```

`instructions:` は省略できます。指定した文字列はスレッド開始時に組み込みの指示に追記されます。別ファイルから読む場合は `instructions: File.read!(Path.join(__DIR__, "INSTRUCTIONS.md"))` と書けます。指示を変更したらスクリプトを再起動してください。

Codex には指示文、依頼内容、対象モジュールのソース、選択箇所の情報、直前のエラーが渡ります。プロジェクトの調査は、その依頼で明示した場合だけ行うよう指示しています。調査の基準は `elixir` コマンドを実行したディレクトリです。

## 開発パネルを外す

`Mix.install` から `:phoenix_playground_dev` の行を削除し、最後の起動行を次のように置き換えます。

```elixir
PhoenixPlayground.start(live: MyApp, open_browser: false)
```

起動後に [http://localhost:4000/](http://localhost:4000/) を開きます。`open_browser: false` を外すとブラウザが自動で開きますが、WSL などで `xdg-open` がない場合は起動に失敗します。

## ローカルのライブラリで試す

GitHub から取得する代わりに、Quick Start の依存を `{:phoenix_playground_dev, path: "/path/to/phoenix_playground_dev"}` に変更します。パスには、このリポジトリの `mix.exs` があるディレクトリを指定してください。

例えば、Codexが使えない場合などにclaudeで中身を置き換えるなどして使用してください。

## ライセンス

[Apache License 2.0](LICENSE)
