defmodule PhoenixPlaygroundDev.Source do
  @moduledoc false
  defstruct [:path, :live]

  def new(live) do
    path = live.module_info(:compile) |> Keyword.fetch!(:source) |> to_string()

    unless Path.extname(path) == ".exs" && function_exported?(live, :__live__, 0) do
      raise ArgumentError, "live: には .exs に定義した LiveView を指定してください"
    end

    %__MODULE__{live: live, path: path}
  end

  def read(source) do
    source.path |> File.read!() |> split!(source.live) |> elem(1)
  end

  # Only replace the selected top-level defmodule, including neither adjacent
  # comments nor Mix.install/start. Elixir token positions are 1-based.
  defp split!(file, live) do
    forms =
      case Code.string_to_quoted!(file, columns: true, token_metadata: true) do
        {:__block__, _, forms} -> forms
        form -> [form]
      end

    matches =
      for {:defmodule, meta, [{:__aliases__, _, parts}, _]} <- forms,
          Module.concat(parts) == live,
          do: meta

    case matches do
      [meta] ->
        unless meta[:end], do: raise("defmodule は do ... end で記述してください")
        lines = String.split(file, "\n")
        {before, rest} = Enum.split(lines, meta[:line] - 1)
        {body, after_lines} = Enum.split(rest, meta[:end][:line] - meta[:line] + 1)
        {head, _} = String.split_at(hd(body), meta[:column] - 1)
        {_, tail} = String.split_at(List.last(body), meta[:end][:column] + 2)
        prefix = Enum.join(before ++ [head], "\n")
        suffix = Enum.join([tail | after_lines], "\n")

        {prefix,
         binary_part(
           file,
           byte_size(prefix),
           byte_size(file) - byte_size(prefix) - byte_size(suffix)
         ), suffix}

      _ ->
        raise "トップレベルに #{inspect(live)} の定義が1つ必要です"
    end
  end

  defp validate!(code, live) do
    case Code.string_to_quoted!(code) do
      {:defmodule, _, [{:__aliases__, _, parts}, [do: _]]} ->
        unless Module.concat(parts) == live, do: raise("モジュール名は変更できません")
        unless split!(code, live) == {"", code, ""}, do: raise("モジュールの外にコメントや記述を追加できません")

      _ ->
        raise "#{inspect(live)} だけを定義してください"
    end
  end

  # Serialize writes across tabs. Keep the last working module on a failed apply.
  def apply_edit(%{path: path, live: live}, old, new) do
    :global.trans({__MODULE__, self()}, fn ->
      validate!(new, live)
      original = File.read!(path)
      {head, ^old, tail} = split!(original, live)
      tmp = path <> ".#{Base.url_encode64(:crypto.strong_rand_bytes(12))}.tmp"

      try do
        compile!(new, path, live)
        File.write!(tmp, [head, new, tail], [:exclusive])
        File.chmod!(tmp, File.stat!(path).mode)
        if File.read!(path) != original, do: raise("編集中にファイルが変更されました")
        File.rename!(tmp, path)
        :ok
      rescue
        e ->
          compile!(old, path, live)
          {:error, Exception.message(e)}
      after
        File.rm(tmp)
      end
    end)
  rescue
    MatchError -> {:error, "別の変更があります。ファイルを直接編集した場合はスクリプトを再起動し、別のタブで変更した場合は再読み込みしてください"}
    e -> {:error, Exception.message(e)}
  end

  defp compile!(code, path, live) do
    {result, diagnostics} =
      Code.with_diagnostics(fn ->
        try do
          Code.compile_string(code, path)
          :ok
        rescue
          e -> {:error, Exception.message(e)}
        end
      end)

    case result do
      :ok ->
        :ok

      {:error, reason} ->
        errors = for %{severity: :error, message: message} <- diagnostics, do: message
        raise Enum.join([reason | errors], "\n")
    end

    for {name, arity} <- [render: 1, __live__: 0] do
      unless function_exported?(live, name, arity),
        do: raise("LiveView の #{name} がありません")
    end
  end
end
