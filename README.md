# PhoenixPlaygroundDev

[Phoenix Playground](https://github.com/phoenix-playground/phoenix_playground) の LiveView をブラウザで操作しながら、Codex に変更を頼めます。画面上の要素を選んで「このボタンを押すと何が起きる？」と質問したり、「押すと 2 ずつ増えるようにして」と変更したりできます。

Phoenix Playground の公式プロジェクトではありません。

> [!WARNING]
> ローカルでの実験用です。生成された Elixir コードは確認なしでコンパイル・実行され、起動した `.exs` に上書き保存されます。Codex の読み取り専用設定は、生成コードの実行には適用されません。重要なデータや秘密情報にアクセスできない隔離環境で、ファイルのコピーを使って試してください。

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
2. 右上の ✦ から「数字と、押すと 1 増えるボタンを作って」と送信します。変更が保存されるとプレビューが更新されます。
3. 入力欄にフォーカスすると Inspect がオンになります。ボタンを選んで次の変更を頼めます。ボタン自体を操作するときは Esc で Inspect を解除します。

[プレビューだけを開く](http://127.0.0.1:4055/preview)こともできます。「直前の変更を戻す」は同じタブで 1 回分だけ使えます。ページ全体を再読み込みすると会話と Undo 履歴は消えます。実行済みの処理による副作用は取り消せません。

変更後のプレビューで実行時エラーが起きると、パネルに表示されます。変更は保存されたままなので、「直前の変更を戻す」で戻すか、「直して」と頼んでください。次の依頼でエラーの内容も Codex に渡ります。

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
PhoenixPlayground.start(live: MyApp)
```

## ローカルのライブラリで試す

GitHub から取得する代わりに、Quick Start の依存を `{:phoenix_playground_dev, path: "/path/to/phoenix_playground_dev"}` に変更します。パスには、このリポジトリの `mix.exs` があるディレクトリを指定してください。

## ライセンス

[Apache License 2.0](LICENSE)
