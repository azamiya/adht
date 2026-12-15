/* =========================================================
   ADHT プロトタイプ — ロジック
   v2.0: 今日のブリーフィングと AI 機能（着手提案・チャット・相談）を廃止。
   タスク管理（一覧・作成/編集・詳細・完了）と設定（インポート/エクスポート）のみ。
   データは localStorage に保存（仕様どおりローカルのみ）。
   ========================================================= */

(() => {
  "use strict";

  // セマンティック バージョニング 2.0.0 準拠。修正ごとに更新する。
  // 仕様書とバージョンを揃える（仕様書 v2.2 ⇔ アプリ v2.2.x）
  const APP_VERSION = "2.2.0";

  // エクスポートJSONの形式バージョン。
  // v2: progress（進捗度 0-100%）追加。
  // v3: brainType に zatsumu（雑務）、completedAt（完了日時、null=未完了）追加。
  // v4: deadline に null（期限なし）を許容（v1.7）。
  // v5: AI機能の廃止（v2.0）に伴い chat / suggestions / firstStep を削除。
  // 旧バージョン（v1〜v4）のインポートは可（欠けたフィールドはデフォルト補完、
  // 廃止フィールド chat / suggestions / firstStep は読み捨てる）。
  const EXPORT_FORMAT_VERSION = 5;

  const STORAGE_KEY = "adht-proto-v1";
  const PRIORITY = {
    gekiomo: { label: "🔥 激重", weight: 4 },
    omoi:    { label: "重い",   weight: 3 },
    futsuu:  { label: "普通",   weight: 2 },
    karui:   { label: "軽い",   weight: 1 },
  };
  const BRAIN = {
    rightBrain: "🎨 右脳",
    leftBrain: "🧮 左脳",
    zatsumu: "🧹 雑務",
  };

  /* ---------- 状態 ---------- */

  let state = load();

  function today(offset = 0) {
    const d = new Date();
    d.setDate(d.getDate() + offset);
    return d.toISOString().slice(0, 10);
  }

  function seedTasks() {
    const done = { ...mkTask("郵便物を出す", "zatsumu", "karui", today(-1)), completedAt: new Date().toISOString(), progress: 100 };
    return [
      mkTask("HDMIキャプチャの調査を行う", "leftBrain", "omoi", today(2)),
      mkTask("ブログのアイキャッチ画像を作る", "rightBrain", "futsuu", today(1)),
      mkTask("経費精算をやる", "leftBrain", "gekiomo", today(0)),
      mkTask("新アプリのアイデアをラフに描く", "rightBrain", "karui", today(4)),
      mkTask("ゴミ出しの準備", "zatsumu", "karui", today(0)),
      mkTask("洗濯物を畳む", "zatsumu", "futsuu", today(1)),
      mkTask("本棚を整理する", "zatsumu", "karui", null), // 期限なし（v1.7）
      done,
    ];
  }

  // deadline: "YYYY-MM-DD" または null（期限なし、v1.7）
  function mkTask(title, brainType, priority, deadline) {
    return {
      id: crypto.randomUUID(),
      title, brainType, priority, deadline,
      progress: 0,       // 進捗度 0/25/50/75/100 %（v1.4）
      completedAt: null, // 完了日時（v1.6。null=未完了。完了＝完了タブへ保管）
      createdAt: new Date().toISOString(),
    };
  }

  function load() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (raw) {
        const s = JSON.parse(raw);
        // 旧バージョンのデータを移行
        (s.tasks || []).forEach((t) => {
          // v2.0: AI機能の廃止に伴い、AI関連フィールドを捨てる
          delete t.context; delete t.chat; delete t.suggestions; delete t.firstStep;
          t.progress = normalizeProgress(t.progress); // v1.3以前のデータ移行
          if (t.completedAt === undefined) t.completedAt = null; // v1.5以前のデータ移行
        });
        // v2.0: 口調・ブリーフィング時刻・相談履歴は廃止。並び替えだけ引き継ぐ
        s.settings = { taskSort: (s.settings || {}).taskSort === "deadline" ? "deadline" : "priority" };
        delete s.consult;
        return s;
      }
    } catch (_) { /* 破損時はシードに戻す */ }
    return null;
  }

  function save() {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
  }

  function initState() {
    state = {
      tasks: seedTasks(),
      settings: { taskSort: "priority" }, // タスク画面の並び替え（v1.7）
      filter: "all",
    };
    save();
  }
  if (!state) initState();

  /* ---------- ユーティリティ ---------- */

  // 期限なし（null）は Infinity を返す
  function daysLeft(deadline) {
    if (!deadline) return Infinity;
    const ms = new Date(deadline) - new Date(today());
    return Math.round(ms / 86400000);
  }

  // v1.6: コンパクト表示に合わせて「残N日」形式に短縮
  // v1.7: 期限なしは「期限なし」。compact（3分割の狭いカード）では2行に収めるため「無期限」
  function deadlineBadge(deadline, compact = false) {
    if (!deadline) return `<span class="badge deadline none">${compact ? "無期限" : "期限なし"}</span>`;
    const d = daysLeft(deadline);
    if (d < 0) return `<span class="badge deadline overdue">超過${-d}日</span>`;
    if (d === 0) return `<span class="badge deadline today">今日</span>`;
    return `<span class="badge deadline">残${d}日</span>`;
  }

  function esc(s) {
    return s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  }

  const $ = (sel) => document.querySelector(sel);

  /* ---------- 画面遷移 ---------- */

  let currentScreen = "list";
  let detailTaskId = null;

  function showScreen(name) {
    currentScreen = name;
    document.querySelectorAll(".app-screen:not(.push-screen)").forEach((el) => {
      el.classList.toggle("active", el.id === `screen-${name}`);
    });
    document.querySelectorAll(".tab").forEach((el) => {
      el.classList.toggle("active", el.dataset.screen === name);
    });
    if (name === "list") renderList();
  }

  function openDetail(id) {
    detailTaskId = id;
    renderDetail();
    $("#screen-detail").classList.add("active", "open");
  }

  function closeDetail() {
    $("#screen-detail").classList.remove("open");
    setTimeout(() => $("#screen-detail").classList.remove("active"), 300);
    detailTaskId = null;
    renderList();
  }

  /* ---------- 完了処理（v1.6: 削除ではなく完了タブへ保管） ---------- */

  function activeTasks() {
    return state.tasks.filter((t) => !t.completedAt);
  }

  function markCompleted(id) {
    const t = state.tasks.find((x) => x.id === id);
    if (t) t.completedAt = new Date().toISOString();
    save();
  }

  function completeTask(id, cardEl) {
    if (cardEl) {
      cardEl.classList.add("done");
      setTimeout(() => {
        markCompleted(id);
        renderList();
      }, 380);
    } else {
      markCompleted(id);
    }
  }

  function restoreTask(id) {
    const t = state.tasks.find((x) => x.id === id);
    if (t) t.completedAt = null;
    save();
    renderList();
  }

  /* ---------- レンダリング: 一覧 ---------- */

  // 軽い順（軽い→激重）に表示。一番軽いものから始めるとエンジンがかかる。
  // 同じ重さなら期限が近い順。期限なしは同じ重さの中で最後（v1.7）。
  //
  // v1.7: タスク画面は並び替えを選べる（mode）。
  //   "priority" = Priority順（上記の軽い順。既定）
  //   "deadline" = 期限順（期限が近い順＝超過→今日→…。期限なしは一番最後。同じ期限なら軽い順）
  function sortTasks(tasks, mode = "priority") {
    const byWeight = (a, b) => PRIORITY[a.priority].weight - PRIORITY[b.priority].weight;
    const byDeadline = (a, b) =>
      (a.deadline || "9999-12-31").localeCompare(b.deadline || "9999-12-31");
    return tasks.sort(mode === "deadline"
      ? (a, b) => byDeadline(a, b) || byWeight(a, b)
      : (a, b) => byWeight(a, b) || byDeadline(a, b));
  }

  function taskSortMode() {
    return state.settings.taskSort === "deadline" ? "deadline" : "priority";
  }

  /* ---------- 進捗度（v1.4: 0〜100%を25%刻み、充電池マークは表示専用） ---------- */

  function normalizeProgress(v) {
    if ([0, 25, 50, 75, 100].includes(v)) return v;
    if (v === 1) return 25; // 旧3段階(1/2/3)からの移行
    if (v === 2) return 50;
    if (v === 3) return 75;
    return 0;
  }

  function batteryHtml(t) {
    const bars = t.progress / 25; // 0〜4目盛り
    return `
      <span class="battery q${bars}" title="進捗 ${t.progress}%">
        <span class="bar"></span><span class="bar"></span><span class="bar"></span><span class="bar"></span>
      </span>`;
  }

  // v1.6: 2行で完結するコンパクトカード（1行目=タイトル / 2行目=電池・Priority・残N日）。
  // 完了ポチは廃止 — 完了はタスク詳細から。タイプは列・フィルタで分かるためバッジなし。
  function taskCardHtml(t) {
    return `
      <div class="task-card" data-id="${t.id}">
        <div class="task-title">${esc(t.title)}</div>
        <div class="task-badges">
          ${batteryHtml(t)}
          <span class="badge p-${t.priority}">${PRIORITY[t.priority].label}</span>
          ${deadlineBadge(t.deadline, true)}
        </div>
      </div>`;
  }

  function doneCardHtml(t) {
    const date = new Date(t.completedAt).toLocaleDateString("ja-JP", { month: "numeric", day: "numeric" });
    return `
      <div class="task-card done-card" data-id="${t.id}">
        <div class="task-title">${esc(t.title)}</div>
        <div class="task-badges">
          <span class="badge brain-${t.brainType}">${BRAIN[t.brainType]}</span>
          <span class="badge done-date">✓ ${date} 完了</span>
          <button class="restore-btn" data-restore="${t.id}">↩ 戻す</button>
        </div>
      </div>`;
  }

  function bindTaskCards(wrap) {
    wrap.querySelectorAll(".task-card:not(.done-card)").forEach((card) => {
      card.addEventListener("click", () => openDetail(card.dataset.id));
    });
    wrap.querySelectorAll("[data-restore]").forEach((b) => {
      b.addEventListener("click", () => restoreTask(b.dataset.restore));
    });
  }

  function renderList() {
    const wrap = $("#taskList");
    const filter = state.filter;
    const scrollEl = wrap.closest(".scroll");
    const active = activeTasks();

    // 並び替えトグル（v1.7）: 選択状態を反映。完了タブは「完了が新しい順」固定なので隠す
    const sortMode = taskSortMode();
    $("#sortRow").classList.toggle("hidden", filter === "done");
    document.querySelectorAll("#taskSort button").forEach((b) =>
      b.classList.toggle("active", b.dataset.sort === sortMode));

    // 完了タブ（v1.6）: 完了が新しい順。「↩ 戻す」で復帰
    if (filter === "done") {
      scrollEl.classList.remove("split");
      const done = state.tasks.filter((t) => t.completedAt)
        .sort((a, b) => b.completedAt.localeCompare(a.completedAt));
      if (!done.length) {
        wrap.innerHTML = `<div class="empty-state"><span class="big">🗂</span>完了したタスクはまだありません</div>`;
        return;
      }
      wrap.innerHTML = done.map(doneCardHtml).join("");
      bindTaskCards(wrap);
      return;
    }

    if (!active.length) {
      scrollEl.classList.remove("split");
      wrap.innerHTML = `<div class="empty-state"><span class="big">🎉</span>タスクゼロ！<br>「＋」からタスクを追加できます</div>`;
      return;
    }

    if (filter === "all") {
      // 「すべて」= 画面を縦3分割。左脳（青・40%）/ 右脳（オレンジ・40%）/ 雑務（グレー・20%）
      scrollEl.classList.add("split");
      const cols = [
        { key: "leftBrain", cls: "left", head: "🧮 左脳", empty: "論理・事務系は<br>ゼロ 🎉" },
        { key: "rightBrain", cls: "right", head: "🎨 右脳", empty: "創造・直感系は<br>ゼロ 🎉" },
        { key: "zatsumu", cls: "zatsumu", head: "🧹 雑務", empty: "雑務は<br>ゼロ 🎉" },
      ];
      wrap.innerHTML = `
        <div class="brain-columns">
          ${cols.map((c) => {
            const tasks = sortTasks(active.filter((t) => t.brainType === c.key), sortMode);
            const cards = tasks.length
              ? tasks.map(taskCardHtml).join("")
              : `<div class="col-empty">${c.empty}</div>`;
            return `
              <div class="brain-col ${c.cls}">
                <div class="brain-col-header">${c.head}<span class="col-count">${tasks.length}</span></div>
                ${cards}
              </div>`;
          }).join("")}
        </div>`;
      bindTaskCards(wrap);
      return;
    }

    scrollEl.classList.remove("split");

    const tasks = sortTasks(active.filter((t) => t.brainType === filter), sortMode);
    if (!tasks.length) {
      wrap.innerHTML = `<div class="empty-state"><span class="big">🎉</span>このタイプのタスクはゼロ！</div>`;
      return;
    }
    wrap.innerHTML = tasks.map(taskCardHtml).join("");
    bindTaskCards(wrap);
  }

  /* ---------- レンダリング: 詳細 ---------- */

  // v2.0: AI提案・チャットを廃止。タイトル・バッジ・進捗・完了ボタンのみ。
  function renderDetail() {
    const t = state.tasks.find((x) => x.id === detailTaskId);
    const body = $("#detailBody");
    if (!t) { body.innerHTML = ""; return; }

    body.innerHTML = `
      <div class="detail-title">${esc(t.title)}</div>
      <div class="detail-badges">
        ${batteryHtml(t)}
        <span class="badge brain-${t.brainType}">${BRAIN[t.brainType]}</span>
        <span class="badge p-${t.priority}">${PRIORITY[t.priority].label}</span>
        ${deadlineBadge(t.deadline)}
      </div>

      <div class="section-label">🔋 進捗</div>
      <div class="progress-card">
        <div class="progress-row">
          <input type="range" id="progressSlider" min="0" max="100" step="25" value="${t.progress}">
          <span class="progress-val" id="progressVal">${t.progress}%</span>
        </div>
        <div class="progress-ticks"><span>0</span><span>25</span><span>50</span><span>75</span><span>100</span></div>
      </div>

      <button class="detail-done-btn" id="detailDone">✓ このタスクを完了する（リストから消えます）</button>
    `;

    // 進捗スライダー（0/25/50/75/100%、電池マークは表示専用）
    const slider = $("#progressSlider");
    slider.addEventListener("input", () => {
      $("#progressVal").textContent = `${slider.value}%`;
      const batt = body.querySelector(".detail-badges .battery");
      if (batt) {
        batt.className = `battery q${Number(slider.value) / 25}`;
        batt.title = `進捗 ${slider.value}%`;
      }
    });
    slider.addEventListener("change", () => {
      t.progress = Number(slider.value);
      save();
      renderList();
    });

    $("#detailDone").addEventListener("click", () => {
      completeTask(t.id);
      closeDetail();
    });
  }

  /* ---------- 作成・編集シート ---------- */

  // noDeadline=true のとき期限なし（v1.7）。deadline は日付入力の値を保持（トグルを戻したら復帰）
  const draft = { title: "", brainType: null, priority: null, deadline: "", noDeadline: false, editingId: null };

  function syncDeadlineUi() {
    $("#inNoDeadline").classList.toggle("active", draft.noDeadline);
    $("#inDeadline").disabled = draft.noDeadline;
  }

  function openSheet(editTask = null) {
    draft.editingId = editTask ? editTask.id : null;
    draft.title = editTask ? editTask.title : "";
    draft.brainType = editTask ? editTask.brainType : null;
    draft.priority = editTask ? editTask.priority : null;
    draft.noDeadline = !!editTask && !editTask.deadline;
    draft.deadline = editTask && editTask.deadline ? editTask.deadline : today(1);
    $("#sheetTitle").textContent = editTask ? "タスクを編集" : "新しいタスク";
    $("#inTitle").value = draft.title;
    $("#inDeadline").value = draft.deadline;
    syncDeadlineUi();
    document.querySelectorAll("#inBrain button").forEach((b) =>
      b.classList.toggle("active", b.dataset.value === draft.brainType));
    document.querySelectorAll("#inPriority button").forEach((b) =>
      b.classList.toggle("active", b.dataset.value === draft.priority));
    validateDraft();
    $("#sheet-backdrop").classList.add("open");
    $("#sheet-create").classList.add("open");
    if (!editTask) setTimeout(() => $("#inTitle").focus(), 350);
  }

  function closeSheet() {
    $("#sheet-backdrop").classList.remove("open");
    $("#sheet-create").classList.remove("open");
  }

  function validateDraft() {
    const ok = draft.title.trim() && draft.brainType && draft.priority && (draft.noDeadline || draft.deadline);
    $("#createSave").disabled = !ok;
  }

  function saveDraft() {
    const deadline = draft.noDeadline ? null : draft.deadline;
    // 編集モード: 既存タスクを更新して詳細に戻る
    if (draft.editingId) {
      const t = state.tasks.find((x) => x.id === draft.editingId);
      if (t) {
        t.title = draft.title.trim();
        t.brainType = draft.brainType;
        t.priority = draft.priority;
        t.deadline = deadline;
        save();
        closeSheet();
        renderList();
        renderDetail();
      }
      return;
    }

    // 新規: 保存したら一覧に戻る（v2.0: AI提案の生成・詳細への遷移は廃止）
    state.tasks.push(mkTask(draft.title.trim(), draft.brainType, draft.priority, deadline));
    save();
    closeSheet();
    renderList();
  }

  /* ---------- イベント配線 ---------- */

  document.querySelectorAll(".tab").forEach((b) => {
    b.addEventListener("click", () => showScreen(b.dataset.screen));
  });

  document.querySelectorAll("#brainFilter button").forEach((b) => {
    b.addEventListener("click", () => {
      state.filter = b.dataset.filter;
      document.querySelectorAll("#brainFilter button").forEach((x) => x.classList.toggle("active", x === b));
      save();
      renderList();
    });
  });

  document.querySelectorAll("#taskSort button").forEach((b) => {
    b.addEventListener("click", () => {
      state.settings.taskSort = b.dataset.sort; // 選択は保存され、次回起動時も維持
      save();
      renderList();
    });
  });

  $("#fabAdd").addEventListener("click", () => openSheet()); // clickイベントを editTask として渡さない
  $("#createCancel").addEventListener("click", closeSheet);
  $("#sheet-backdrop").addEventListener("click", closeSheet);
  $("#createSave").addEventListener("click", saveDraft);

  $("#inTitle").addEventListener("input", (e) => { draft.title = e.target.value; validateDraft(); });
  $("#inDeadline").addEventListener("change", (e) => { draft.deadline = e.target.value; validateDraft(); });
  $("#inNoDeadline").addEventListener("click", () => {
    draft.noDeadline = !draft.noDeadline;
    syncDeadlineUi();
    validateDraft();
  });

  document.querySelectorAll("#inBrain button").forEach((b) => {
    b.addEventListener("click", () => {
      draft.brainType = b.dataset.value;
      document.querySelectorAll("#inBrain button").forEach((x) => x.classList.toggle("active", x === b));
      validateDraft();
    });
  });
  document.querySelectorAll("#inPriority button").forEach((b) => {
    b.addEventListener("click", () => {
      draft.priority = b.dataset.value;
      document.querySelectorAll("#inPriority button").forEach((x) => x.classList.toggle("active", x === b));
      validateDraft();
    });
  });

  $("#detailBack").addEventListener("click", closeDetail);
  $("#detailEdit").addEventListener("click", () => {
    const t = state.tasks.find((x) => x.id === detailTaskId);
    if (t) openSheet(t);
  });
  $("#detailDelete").addEventListener("click", () => {
    if (detailTaskId) {
      state.tasks = state.tasks.filter((t) => t.id !== detailTaskId);
      save();
    }
    closeDetail();
  });

  /* ---------- iOS風ダイアログ ---------- */

  function showDialog({ title, message, okLabel = "OK", onOk, onCancel }) {
    $("#dialogTitle").textContent = title;
    $("#dialogMsg").textContent = message;
    $("#dialogOk").textContent = okLabel;
    const backdrop = $("#dialog-backdrop");
    backdrop.classList.add("open");

    const close = () => {
      backdrop.classList.remove("open");
      $("#dialogOk").onclick = null;
      $("#dialogCancel").onclick = null;
    };
    $("#dialogOk").onclick = () => { close(); if (onOk) onOk(); };
    $("#dialogCancel").onclick = () => { close(); if (onCancel) onCancel(); };
  }

  /* ---------- インポート / エクスポート（JSONコピペ, 仕様 §2.4） ---------- */

  const VALID_BRAIN = ["rightBrain", "leftBrain", "zatsumu"];
  const VALID_PRIORITY = Object.keys(PRIORITY);

  function setIoStatus(msg, isError = false) {
    const el = $("#ioStatus");
    el.textContent = msg;
    el.style.color = isError ? "var(--ios-red)" : "var(--ios-green)";
  }

  function buildExportJson() {
    return JSON.stringify({
      format: "adht-tasks",
      version: EXPORT_FORMAT_VERSION,
      exportedAt: new Date().toISOString(),
      tasks: state.tasks,
    }, null, 2);
  }

  // エクスポート①: クリップボードにコピー
  $("#exportCopyBtn").addEventListener("click", () => {
    const json = buildExportJson();
    $("#ioArea").value = json;
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(json)
        .then(() => setIoStatus(`✓ ${state.tasks.length}件をクリップボードにコピーしました`))
        .catch(() => setIoStatus(`✓ ${state.tasks.length}件を下の欄に出しました（手動でコピーしてください）`));
    } else {
      setIoStatus(`✓ ${state.tasks.length}件を下の欄に出しました（手動でコピーしてください）`);
    }
  });

  // エクスポート②: JSONファイルとして保存
  $("#exportFileBtn").addEventListener("click", () => {
    const blob = new Blob([buildExportJson()], { type: "application/json" });
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = `adht-tasks-${today(0)}.json`;
    a.click();
    URL.revokeObjectURL(a.href);
    setIoStatus(`✓ ${state.tasks.length}件を ${a.download} として保存しました`);
  });

  // インポート共通処理（貼り付け / ファイル選択の両方から呼ぶ）
  function runImport(raw) {
    raw = (raw || "").trim();
    if (!raw) { setIoStatus("インポートするJSONを貼り付けてください", true); return; }

    let parsed;
    try {
      parsed = JSON.parse(raw);
    } catch (_) {
      setIoStatus("JSONとして読めませんでした。コピペが途中で切れていないか確認してください", true);
      return;
    }

    // エンベロープ形式 / 素のタスク配列のどちらも受け付ける
    const rawTasks = Array.isArray(parsed) ? parsed : parsed.tasks;
    if (parsed && !Array.isArray(parsed) && parsed.format && parsed.format !== "adht-tasks") {
      setIoStatus(`知らない形式です（format: ${parsed.format}）。何も変更していません`, true);
      return;
    }
    // 互換ルール: 古い形式（v1 = アプリv1.3.0以前）は取り込める。
    // 自分より新しい形式へのダウングレードインポートは非対応。
    if (parsed && !Array.isArray(parsed) && typeof parsed.version === "number" &&
        parsed.version > EXPORT_FORMAT_VERSION) {
      setIoStatus(`このJSONはより新しい形式（version ${parsed.version}）です。アプリを更新してからインポートしてください`, true);
      return;
    }
    if (!Array.isArray(rawTasks)) {
      setIoStatus("tasks の配列が見つかりません。何も変更していません", true);
      return;
    }

    // バリデーション＋欠けたフィールドをデフォルト補完（旧バージョンJSONのマイグレーション）
    const imported = [];
    for (const r of rawTasks) {
      if (!r || typeof r.title !== "string" || !r.title.trim()) {
        setIoStatus("title のないタスクが含まれています。何も変更していません", true);
        return;
      }
      imported.push({
        id: typeof r.id === "string" ? r.id : crypto.randomUUID(),
        title: r.title.trim(),
        brainType: VALID_BRAIN.includes(r.brainType) ? r.brainType : "leftBrain",
        priority: VALID_PRIORITY.includes(r.priority) ? r.priority : "futsuu",
        // null=期限なし（v4〜）。欠落・不正値は従来どおり翌日で補完
        deadline: r.deadline === null ? null
          : /^\d{4}-\d{2}-\d{2}$/.test(r.deadline || "") ? r.deadline : today(1),
        // v4以前の chat / suggestions / firstStep（AI機能、v2.0で廃止）は読み捨てる
        progress: normalizeProgress(r.progress), // v1(進捗なし)は0で補完、旧3段階は%へ変換
        completedAt: typeof r.completedAt === "string" ? r.completedAt : null, // v2以前はnull補完
        createdAt: r.createdAt || new Date().toISOString(),
      });
    }

    showDialog({
      title: "タスクをインポート",
      message: `${imported.length}件のタスクを取り込みます。\n既存の${state.tasks.length}件は置き換えられます。`,
      okLabel: "インポート",
      onOk: () => {
        state.tasks = imported;
        save();
        renderList();
        setIoStatus(`✓ ${imported.length}件のタスクをインポートしました`);
      },
      onCancel: () => setIoStatus("インポートをキャンセルしました"),
    });
  }

  // インポート①: テキスト欄の貼り付けから
  $("#importPasteBtn").addEventListener("click", () => runImport($("#ioArea").value));

  // インポート②: JSONファイルを選択
  $("#importFileBtn").addEventListener("click", () => $("#importFileInput").click());
  $("#importFileInput").addEventListener("change", (e) => {
    const file = e.target.files[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = () => {
      $("#ioArea").value = reader.result;
      runImport(reader.result);
    };
    reader.onerror = () => setIoStatus("ファイルを読み込めませんでした", true);
    reader.readAsText(file);
    e.target.value = ""; // 同じファイルを続けて選べるようにリセット
  });

  $("#resetBtn").addEventListener("click", () => {
    if (confirm("サンプルデータに戻しますか？")) {
      initState();
      showScreen("list");
      renderList();
    }
  });

  /* ---------- 起動 ---------- */

  document.querySelectorAll("#brainFilter button").forEach((x) => {
    x.classList.toggle("active", x.dataset.filter === (state.filter || "all"));
  });
  $("#appVersion").textContent = `ADHT v${APP_VERSION}`;

  // 署名期限バッジ（仕様 §2.7。v2.1 追加、v2.2 で数え方を変更）。
  // 実機ではアプリ内の署名ファイル（embedded.mobileprovision）から期限を読む。
  // プロトタイプはモックとして「4日後の 17:38 に切れる」期限を表示する
  // （動作確認用: URL に ?expiry=0 のように付けると N 日後にできる。0 = 期限日当日）。
  // 残り日数 = 期限日の日付 − 今日の日付（日付単位。入れ直さないといけない期限日が 0）。
  // 0 のとき iOS はバッジを表示できないので、アイコンのバッジは消える。
  (() => {
    const q = new URLSearchParams(location.search).get("expiry");
    const offsetDays = q !== null && /^\d+$/.test(q) ? Number(q) : 4;
    const expiry = new Date();
    expiry.setDate(expiry.getDate() + offsetDays);
    expiry.setHours(17, 38, 0, 0);
    const startOfDay = (d) => new Date(d.getFullYear(), d.getMonth(), d.getDate());
    const daysLeftToExpiry = Math.max(0,
      Math.round((startOfDay(expiry) - startOfDay(new Date())) / 86400000));
    const wd = "日月火水木金土"[expiry.getDay()];
    const hm = `${expiry.getHours()}:${String(expiry.getMinutes()).padStart(2, "0")}`;
    const badge = $("#expiryBadge");
    badge.textContent = daysLeftToExpiry;
    badge.style.display = daysLeftToExpiry === 0 ? "none" : "";
    $("#expiryDate").textContent = `${expiry.getMonth() + 1}/${expiry.getDate()}(${wd}) ${hm} まで`;
    $("#expiryLeft").textContent = daysLeftToExpiry === 0
      ? `あと 0 日（今日 ${hm} に切れます。バッジは 0 のため非表示）`
      : `あと ${daysLeftToExpiry} 日（アイコンのバッジにも表示中）`;
  })();
  document.querySelector(".proto-header span").textContent =
    `ADHT プロトタイプ v${APP_VERSION} ／ iPhone 17 モック（データは localStorage 保存）`;
  const hash = location.hash.slice(1);
  const initial = ["list", "settings"].includes(hash) ? hash : "list";
  showScreen(initial);
  renderList();
  if (hash === "done") { // 動作確認用: 完了タブ
    state.filter = "done";
    document.querySelectorAll("#brainFilter button").forEach((x) =>
      x.classList.toggle("active", x.dataset.filter === "done"));
    showScreen("list");
  }
  if (hash === "detail" && activeTasks().length) openDetail(activeTasks()[0].id); // 動作確認用
  if (hash === "dialog") { // 動作確認用
    showScreen("settings");
    showDialog({
      title: "タスクをインポート",
      message: "4件のタスクを取り込みます。\n既存の4件は置き換えられます。",
      okLabel: "インポート",
    });
  }
})();
