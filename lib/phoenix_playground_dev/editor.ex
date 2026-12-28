defmodule PhoenixPlaygroundDev.Editor do
  @moduledoc false
  use Phoenix.LiveView
  alias PhoenixPlaygroundDev.{Preview, Source}

  def mount(_, %{"live" => live}, socket) do
    source = Source.new(live)

    codex =
      if connected?(socket) do
        :ok = Preview.subscribe()
        instructions = socket.endpoint.config(:playground_dev_instructions)
        timeout = socket.endpoint.config(:playground_dev_timeout)
        {:ok, pid} = PhoenixPlaygroundDev.Codex.start_link(instructions, timeout)
        pid
      end

    {:ok,
     assign(socket,
       codex: codex,
       undone: false,
       source: source,
       code: Source.read(source),
       draft: "",
       log: [],
       focus: nil,
       busy: false,
       undo: nil,
       rev: 0,
       error: nil
     )}
  end

  def handle_event("focus", %{"target" => target}, socket) do
    {:noreply, assign(socket, focus: target)}
  end

  def handle_event("clear", _, socket), do: {:noreply, assign(socket, focus: nil)}

  def handle_event("draft", %{"text" => text}, socket),
    do: {:noreply, assign(socket, draft: text)}

  def handle_event(
        "ask",
        %{"text" => text},
        %{assigns: %{busy: false} = a} = socket
      ) do
    text = String.trim(text)

    if text == "" do
      {:noreply, socket}
    else
      request = %{
        instruction: text,
        selected: a.focus,
        current_code: a.code,
        undo_since_last_request: a.undone,
        last_error: a.error
      }

      PhoenixPlaygroundDev.Codex.ask(a.codex, request)

      {:noreply,
       assign(socket,
         busy: true,
         undone: false,
         draft: "",
         error: nil,
         log: ["あなた · #{text} #{a.focus}" | a.log]
       )}
    end
  end

  def handle_event("ask", _, socket), do: {:noreply, socket}

  def handle_event("undo", _, %{assigns: %{busy: false, undo: code}} = socket)
      when is_binary(code) do
    save(socket, code, nil, "元に戻しました")
  end

  def handle_event("undo", _, socket), do: {:noreply, socket}

  def handle_info({:codex, {:ok, %{"message" => msg, "code" => code}}}, socket)
      when is_binary(msg) and is_binary(code) do
    code = String.trim(code)
    msg = String.trim(msg)
    a = socket.assigns

    cond do
      code == "" ->
        {:noreply, assign(socket, busy: false, log: ["Codex · " <> msg | a.log])}

      code == String.trim(a.code) ->
        {:noreply, assign(socket, busy: false, log: ["変更はありませんでした" | a.log])}

      true ->
        report = if msg == "", do: "変更を反映しました", else: msg
        save(socket, code, a.code, "Codex · " <> report)
    end
  end

  def handle_info({:codex, {:error, reason}}, socket),
    do: {:noreply, assign(socket, busy: false, error: reason)}

  def handle_info({:codex, other}, socket),
    do: {:noreply, assign(socket, busy: false, error: inspect(other, limit: 10))}

  # The change is already saved. Show the error and pass it to the next request.
  def handle_info({:preview_error, reason}, socket),
    do: {:noreply, assign(socket, error: "プレビューでエラーが発生しました。\n" <> reason)}

  defp save(socket, code, undo, report) do
    a = socket.assigns

    case Source.apply_edit(a.source, a.code, code) do
      :ok ->
        {:noreply,
         assign(socket,
           code: code,
           busy: false,
           undo: undo,
           undone: is_nil(undo),
           focus: nil,
           rev: a.rev + 1,
           error: nil,
           log: [report | a.log]
         )}

      {:error, reason} ->
        {:noreply, assign(socket, busy: false, error: "変更を反映できませんでした。\n" <> reason)}
    end
  end

  @js ~S"""
  (() => {
    // Panel controls work as soon as the initial HTML is visible.
    const byId = id => document.getElementById(id);
    const toggle = () => byId("inspect");
    const reset = () => {
      if (toggle()) toggle().checked = false;
      byId("preview")?.contentDocument?.querySelector("[data-inspecting]")?.removeAttribute("data-inspecting");
    };
    const setPanel = open => {
      document.body.classList.toggle("editing", open);
      byId("open-panel").setAttribute("aria-expanded", String(open));
      if (!open) reset();
      (open ? byId("question") || byId("close-panel") : byId("open-panel")).focus();
    };
    document.addEventListener("click", e => {
      if (e.target.closest("#open-panel")) setPanel(true);
      if (e.target.closest("#close-panel")) setPanel(false);
    });
    const escape = e => {
      if (e.key === "Escape" && document.body.classList.contains("editing")) {
        if (toggle()?.checked) reset();
        else setPanel(false);
      }
    };
    document.addEventListener("keydown", escape);
    document.addEventListener("keydown", e => {
      if (e.target.id !== "question" || e.key !== "Enter" || !(e.ctrlKey || e.metaKey) || e.isComposing || e.repeat) return;
      e.preventDefault();
      // LiveView keeps the value of a focused input, so leave it as a click would.
      const send = byId("send");
      if (!send.disabled) { send.focus(); send.click(); }
    });

    let pendingDraft = null;
    document.addEventListener("input", e => {
      if (e.target.id === "question" && !document.body.classList.contains("ready")) {
        pendingDraft = e.target.value;
      }
    });
    const setReady = ready => {
      document.body.classList.toggle("ready", ready);
      byId("open-panel").setAttribute("aria-expanded", String(document.body.classList.contains("editing")));
      if (toggle()) toggle().disabled = !ready;
      const input = byId("question");
      if (!input) return;
      byId("send").disabled = !ready || input.readOnly;
      if (!ready) return reset();
      if (pendingDraft !== null) {
        input.value = pendingDraft;
        pendingDraft = null;
        input.dispatchEvent(new Event("input", {bubbles: true}));
      }
      if (input === document.activeElement && !input.readOnly) toggle().checked = true;
    };

    window.hooks.Picker = {
      mounted() {
        const frame = this.el;
        const panel = byId("panel");
        this.events = new AbortController();
        const {signal} = this.events;
        panel.addEventListener("focusin", e => {
          if (e.target.id === "question" && !e.target.readOnly && !toggle().disabled) toggle().checked = true;
        }, {signal});
        panel.addEventListener("change", e => {
          if (e.target === toggle() && !e.target.checked) reset();
        }, {signal});
        panel.addEventListener("submit", reset, {capture: true, signal});
        const bind = () => {
          const doc = frame.contentDocument;
          if (!doc || doc.bound) return;
          doc.bound = true;
          doc.addEventListener("keydown", escape);
          const style = doc.createElement("style");
          style.textContent = "[data-inspecting]{outline:3px solid #0c9985!important;cursor:crosshair!important}";
          doc.head.append(style);
          doc.addEventListener("pointerover", e => {
            if (!toggle()?.checked) return;
            doc.querySelector("[data-inspecting]")?.removeAttribute("data-inspecting");
            e.target.setAttribute("data-inspecting", "");
          }, true);
          doc.addEventListener("click", e => {
            if (!toggle()?.checked || !e.isTrusted) return;
            e.preventDefault(); e.stopImmediatePropagation();
            const el = e.target, path = [];
            for(let n = el; n && n !== doc.body; n = n.parentElement) {
              path.unshift(n.localName + (n.id ? "#"+n.id : ":nth-child("+([...n.parentElement.children].indexOf(n)+1)+")"));
              if(n.id) break;
            }
            const target = [path.join(" > "), el.getAttribute("phx-click"), el.textContent.trim().slice(0,80)].filter(Boolean).join(" · ");
            this.pushEvent("focus", {target});
            document.getElementById("question")?.focus();
          }, true);
        };
        frame.onload = bind; bind();
        setReady(true);
      },
      disconnected() { setReady(false) },
      reconnected() { setReady(true) },
      destroyed() {
        this.events.abort();
        document.body.classList.remove("ready");
      }
    };
  })();
  """
  @css """
  *{box-sizing:border-box}
  body{margin:0;color:#16362e;background:white;font:15px/1.55 system-ui;--panel:clamp(350px,34vw,480px)}
  main{position:fixed;inset:0;overflow:hidden}
  iframe{display:block;width:100%;height:100%;border:0;transition:width .22s ease}
  .editing iframe{width:calc(100% - var(--panel))}
  aside{position:absolute;inset:0 0 0 auto;width:var(--panel);background:white;border-left:1px solid #dae2dc;
    transform:translateX(100%);visibility:hidden;transition:transform .22s ease,visibility 0s .22s}
  .editing aside{transform:none;visibility:visible;transition-delay:0s;box-shadow:-6px 0 24px #16362e0a}
  header,form,aside{display:flex;gap:12px}
  header{align-items:center;padding-bottom:14px;border-bottom:1px solid #dae2dc}
  header strong{font-size:18px;margin-right:auto}
  .ready #preparing{display:none}
  #preparing{font-size:13px;color:#476458}
  #mode{align-self:flex-start;cursor:pointer;display:flex;align-items:center;gap:5px;font-size:14px}
  #mode:has(:checked){color:#155c49;font-weight:600}
  #mode:has(:checked)::after{content:"要素を選択中 · Esc で解除";font-size:12px;font-weight:400}
  form:has(textarea[readonly]) #mode{display:none}
  #inspect{accent-color:#155c49;width:16px;height:16px}
  #open-panel,#close-panel{display:grid;place-items:center;border-radius:50%;padding:0}
  #open-panel{position:absolute;top:16px;right:16px;width:42px;height:42px;box-shadow:0 2px 10px #16362e26}
  #open-panel:hover{background:#207c60}
  .editing #open-panel{display:none}
  #close-panel{width:34px;height:34px;font-size:21px}
  textarea{width:100%;border:1px solid #dae2dc;border-radius:14px}
  aside,form{flex-direction:column}aside{padding:18px;min-height:0;overflow:auto}section{flex:1;overflow:auto;min-height:100px;display:flex;flex-direction:column-reverse}
  p{white-space:pre-wrap;overflow-wrap:anywhere;margin:6px 0;padding:10px;border-radius:10px;background:#f1f6f4}
  textarea{padding:12px;height:95px;font:inherit;resize:vertical}button{font:inherit;cursor:pointer;border:0;background:#155c49;color:white;border-radius:9px;padding:8px 14px}
  button:disabled{opacity:.5;cursor:default}.light{background:#e6eee9;color:#164c40;overflow-wrap:anywhere}
  aside,main>*{min-width:0}
  [role=alert]{color:#9e3025}
  @media(max-width:760px){
    .editing iframe{width:100%;height:42%}
    aside{inset:42% 0 0;width:100%;border:0;border-top:1px solid #dae2dc;padding:12px}
    header{padding-bottom:8px}textarea{height:70px;font-size:16px}
  }
  @media(prefers-reduced-motion:reduce){iframe,aside{transition:none}}
  """

  def render(assigns) do
    assigns = assign(assigns, js: @js, css: @css)

    ~H"""
    <script><%= Phoenix.HTML.raw(@js) %></script>
    <style><%= Phoenix.HTML.raw(@css) %></style>
    <main>
      <iframe id="preview" phx-hook="Picker" src={"/preview?v=#{@rev}"} title="プレビュー"></iframe>
      <button id="open-panel" aria-expanded="false" aria-controls="panel" aria-label="Codex を開く" title="Codex を開く">
        <svg width="23" height="23" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
          <path d="M10 3Q11 12 19 13Q11 14 10 23Q9 14 1 13Q9 12 10 3M19 0Q19.5 4.5 24 5Q19.5 5.5 19 10Q18.5 5.5 14 5Q18.5 4.5 19 0"/>
        </svg>
      </button>
      <aside id="panel" aria-label="Codex">
        <header>
          <strong>Codex</strong>
          <span id="preparing" role="status">準備中..</span>
          <button id="close-panel" class="light" aria-label="閉じる" title="閉じる (Esc)">×</button>
        </header>
        <section aria-live="polite">
          <p :for={line <- @log}>{line}</p>
          <p :if={@log == []}>作りたいものを教えてください。画面ができたら、Inspect で変更したい箇所を選べます。</p>
        </section>
        <p :if={@error} role="alert">{@error}</p>
        <form id="ask" phx-submit="ask" phx-change="draft">
          <button :if={@focus} class="light" type="button" phx-click="clear">{@focus} ×</button>
          <label id="mode" phx-update="ignore"><input type="checkbox" id="inspect" disabled={!connected?(@socket)} /> Inspect</label>
          <textarea id="question" name="text" required readonly={@busy} placeholder="例：買い物リストを作って">{@draft}</textarea>
          <button id="send" title="送信 (Ctrl+Enter)" disabled={@busy || !connected?(@socket)}>{if @busy, do: "応答待ち…", else: "送信"}</button>
          <button :if={@undo} type="button" class="light" phx-click="undo" disabled={@busy}>直前の変更を戻す</button>
        </form>
      </aside>
    </main>
    """
  end
end
