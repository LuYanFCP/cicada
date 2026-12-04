"use strict";

const $ = id => document.getElementById(id);
const events = [
  { title: "产品周会", start: 600, end: 630 },
  { title: "设计评审", start: 660, end: 690 },
  { title: "发布排期", start: 665, end: 705 }
];
const startTimes = [605, 670, 840];
const records = new Map();
let slot = 0;
let running = null;
let selected = null;
let agent = null;

function clock(minutes) {
  return [Math.floor(minutes / 60), minutes % 60].map(n => String(n).padStart(2, "0")).join(":");
}

function element(tag, text, className) {
  const node = document.createElement(tag);
  node.textContent = text;
  if (className) node.className = className;
  return node;
}

function showScreen(screen) {
  document.querySelectorAll("main > section").forEach(section => { section.hidden = section.id !== screen; });
  document.querySelectorAll("[data-screen]").forEach(button => {
    if (button.dataset.screen === screen) button.setAttribute("aria-current", "page");
    else button.removeAttribute("aria-current");
  });
  if (screen === "records") renderLibrary();
  if (screen === "agent") renderAgent();
  $(screen + "-heading").focus({ preventScroll: true });
}

function overlapping() {
  return events.filter(event => event.start <= startTimes[slot] && startTimes[slot] < event.end);
}

function matchAtStart() {
  if (!$("match-setting").checked) return { title: null, reason: "日历命名开关已关闭。这场记录使用常规标题。" };
  if ($("permission").value !== "granted") return { title: null, reason: "Thoth 缺少日历权限，录制照常进行。" };
  const matches = overlapping();
  if (matches.length > 1) return { title: null, reason: "两场日程都在进行，Thoth 跳过自动匹配，避免挂错会。" };
  if (!matches.length) return { title: null, reason: "此时没有进行中的定时会议。全天日程不参与匹配。" };
  return { title: matches[0].title, reason: "开始时只有这一场定时会议。保存后可用日历会名查找纪要。" };
}

function renderCapture() {
  const active = overlapping();
  const saved = records.get(slot);
  $("current-clock").textContent = clock(startTimes[slot]);
  $("scenarios").disabled = Boolean(running);
  $("events").replaceChildren(...events.map(event => {
    const row = document.createElement("li");
    const time = element("time", clock(event.start) + "–" + clock(event.end));
    const now = active.includes(event);
    row.classList.toggle("active", now);
    row.append(time, element("strong", event.title), element("small", now ? "进行中" : ""));
    return row;
  }));
  $("record-dot").classList.toggle("live", Boolean(running));
  $("record-state").textContent = running ? "正在记录" : saved ? "记录已保存" : "准备记录";
  $("record-eyebrow").textContent = running ? "开始时的匹配结果" : saved ? "记录标题" : "设置 › 通用";
  let heading = "日历命名已开启";
  let explanation = "开始时正好有一场定时会议，Thoth 就会采用它的会名。";
  if (running) {
    heading = running.title || "使用常规标题";
    explanation = running.reason;
  } else if (saved) {
    heading = saved.title;
    explanation = "打开这份记录，或选择另一个时间体验不同的匹配结果。";
  } else if (!$("match-setting").checked || $("permission").value === "denied") {
    heading = $("match-setting").checked ? "日历尚未授权" : "日历命名已关闭";
    explanation = "仍可开始记录。生成纪要后，Thoth 会用纪要标题命名。";
  }
  $("recorder-heading").textContent = heading;
  $("record-explanation").textContent = explanation;
  $("record-action").textContent = running ? "结束并查看纪要" : saved ? "打开这场记录" : "开始记录";
}

function openRecord(record) {
  selected = record.slot;
  $("library-query").value = "";
  showScreen("records");
}

function handleRecording() {
  const saved = records.get(slot);
  if (saved) { openRecord(saved); return; }
  if (!running) {
    running = matchAtStart();
    renderCapture();
    return;
  }
  const sample = samples[slot];
  const record = { slot, sample, calendarTitle: running.title, title: running.title || sample.meta.title,
    rawTitle: "会议 12月4日 " + clock(startTimes[slot]) };
  records.set(slot, record);
  running = null;
  agent = null;
  renderCapture();
  openRecord(record);
}

function visibleRecords(query, includeNotes) {
  const q = query.trim().toLocaleLowerCase();
  return [...records.values()].sort((a, b) => b.slot - a.slot).filter(record => {
    if (!q) return true;
    const { sample, title, calendarTitle } = record;
    const searchable = [title, calendarTitle, ...sample.lines.flatMap(line => [line.src, line.dst])];
    if (includeNotes) {
      const notes = sample.notes;
      searchable.push(notes.title, notes.summary, ...notes.conclusions.map(item => item.text),
        ...notes.todos.flatMap(item => [item.text, item.owner]), record.rawTitle);
    }
    return searchable.some(text => typeof text === "string" && text.toLocaleLowerCase().includes(q));
  });
}

function renderRows(container, list, current, choose) {
  container.replaceChildren(...list.map(record => {
    const button = element("button", "");
    button.setAttribute("aria-pressed", String(record.slot === current));
    button.append(element("span", record.title), element("small", "12 月 4 日 · " + clock(startTimes[record.slot])));
    button.addEventListener("click", () => choose(record));
    return button;
  }));
}

function showNotes(container, record) {
  const notes = record.sample.notes;
  const rows = [];
  for (const [label, items] of [["结论", notes.conclusions], ["待办", notes.todos]]) {
    for (const item of items) {
      const row = element("div", "", "note-item");
      row.append(element("strong", label), element("span", item.text + (item.owner ? "（" + item.owner + "）" : "")));
      rows.push(row);
    }
  }
  container.replaceChildren(element("p", notes.summary, "note-summary"), ...rows);
}

function renderLibrary() {
  const visible = visibleRecords($("library-query").value, false);
  if (!visible.some(record => record.slot === selected)) selected = visible[0]?.slot ?? null;
  const current = records.get(selected);
  $("library-count").textContent = visible.length + " 场记录";
  renderRows($("library-rows"), visible, selected, record => { selected = record.slot; renderLibrary(); });
  $("saved-record").hidden = !current;
  $("record-empty").hidden = Boolean(current);
  if (!current) {
    $("empty-title").textContent = records.size ? "没有匹配的会议" : "还没有示例记录";
    $("empty-help").textContent = records.size ? "换个关键词，或清空搜索查看全部记录。" : "先在记录现场开始并结束一场示例会议。";
    $("empty-action").textContent = records.size ? "清空搜索" : "去记录现场";
    return;
  }
  $("saved-time").textContent = "12 月 4 日 · " + clock(startTimes[current.slot]) + " · 5 分钟";
  $("saved-title").textContent = current.title;
  showNotes($("saved-notes"), current);
  $("search-original").hidden = !current.calendarTitle;
  $("alias-hint").textContent = current.calendarTitle
    ? "这份记录保存的日历会名是「" + current.calendarTitle + "」。改名后仍能按它搜索。"
    : "这份记录沿用常规标题，可按记录名或逐字稿关键词搜索。";
}

function submitAgent() {
  const query = $("agent-query").value.trim();
  const hits = visibleRecords(query, true);
  agent = { query, hits, chosen: hits[0] || null, reading: null };
  $("tool-log").open = false;
  renderAgent();
}

function showTranscript(container, lines) {
  const list = element("ol", "", "transcript");
  for (const line of lines) {
    const row = element("li", "");
    const bilingual = element("div", "");
    bilingual.append(element("p", line.src), element("p", line.dst));
    row.append(element("time", clock(Math.floor(line.t))), bilingual);
    list.append(row);
  }
  container.replaceChildren(list);
}

function toolText(name, args, result) {
  return JSON.stringify({ name, arguments: args }, null, 2) + "\n\n返回（已解析）\n" + JSON.stringify(result, null, 2);
}

function renderAgent() {
  const hit = agent?.chosen;
  $("agent-hit").hidden = !hit;
  $("agent-wait").hidden = Boolean(hit);
  $("tool-log").hidden = !agent;
  $("agent-count").textContent = agent ? "找到 " + agent.hits.length + " 场记录" : "";
  $("agent-to-capture").hidden = Boolean(records.size);
  $("agent-rows").replaceChildren();
  $("agent-answer").replaceChildren();
  if (!agent) {
    $("agent-wait").querySelector("h2").textContent = "等待查询";
    $("agent-wait").querySelector("p").textContent = "输入关键词，或留空列出本次演示保存的会议。";
    return;
  }
  const entries = agent.hits.map(record => ({ ...record.sample.meta, title: record.title }));
  const calls = [toolText("list_meetings", agent.query ? { query: agent.query } : {}, { meetings: entries })];
  renderRows($("agent-rows"), agent.hits, hit?.slot, record => {
    agent.chosen = record;
    agent.reading = null;
    renderAgent();
  });
  if (!hit) {
    $("agent-wait").querySelector("h2").textContent = "没有匹配的记录";
    $("agent-wait").querySelector("p").textContent = records.size ? "换一个会名或关键词再查一次。" : "先保存一场示例会议，再来读它的纪要。";
  } else {
    $("agent-record-title").textContent = hit.title;
    const args = { meeting_id: hit.sample.meta.id };
    const result = { id: args.meeting_id, title: hit.title };
    if (agent.reading === "notes") {
      showNotes($("agent-answer"), hit);
      calls.push(toolText("get_meeting_notes", args, { ...result, notes: hit.sample.notes }));
    } else if (agent.reading === "lines") {
      showTranscript($("agent-answer"), hit.sample.lines);
      calls.push(toolText("get_meeting_transcript", args, { ...result, lines: hit.sample.lines }));
    } else {
      $("agent-answer").append(element("p", "选择上面的读取方式，查看这场会议保存的内容。", "fine"));
    }
  }
  $("tool-json").textContent = calls.join("\n\n────────────\n\n");
}

document.querySelectorAll("[data-screen]").forEach(button => button.addEventListener("click", () => showScreen(button.dataset.screen)));
$("scenarios").addEventListener("change", event => {
  if (event.target.checked) {
    slot = Number(event.target.value);
    renderCapture();
  }
});
$("record-action").addEventListener("click", handleRecording);
$("settings-open").addEventListener("click", () => $("settings").showModal());
$("settings").addEventListener("change", renderCapture);
$("settings").addEventListener("close", renderCapture);
$("library-query").addEventListener("input", renderLibrary);
$("empty-action").addEventListener("click", () => {
  if (!records.size) { showScreen("capture"); return; }
  $("library-query").value = "";
  renderLibrary();
  $("library-query").focus();
});
$("rename-open").addEventListener("click", () => {
  $("rename-input").value = records.get(selected).title;
  $("rename").showModal();
  $("rename-input").focus();
  $("rename-input").select();
});
$("rename-cancel").addEventListener("click", () => $("rename").close());
$("rename-form").addEventListener("submit", event => {
  event.preventDefault();
  const record = records.get(selected);
  const title = $("rename-input").value.trim();
  record.title = title || record.calendarTitle || record.sample.meta.title;
  record.rawTitle = title || "会议 12月4日 " + clock(startTimes[record.slot]);
  $("rename").close();
  agent = null;
  renderCapture();
  openRecord(record);
});
$("search-original").addEventListener("click", () => {
  $("library-query").value = records.get(selected).calendarTitle;
  renderLibrary();
  $("library-query").focus();
});
$("ask-agent").addEventListener("click", () => {
  const record = records.get(selected);
  $("agent-query").value = record.calendarTitle || record.title;
  showScreen("agent");
  submitAgent();
});
$("agent-form").addEventListener("submit", event => { event.preventDefault(); submitAgent(); });
$("agent-query").addEventListener("input", () => { agent = null; renderAgent(); });
$("agent-to-capture").addEventListener("click", () => showScreen("capture"));
$("agent-notes").addEventListener("click", () => { agent.reading = "notes"; renderAgent(); });
$("agent-lines").addEventListener("click", () => { agent.reading = "lines"; renderAgent(); });
$("reset").addEventListener("click", () => {
  records.clear();
  slot = 0;
  running = null;
  selected = null;
  agent = null;
  document.querySelector('input[name="slot"][value="0"]').checked = true;
  $("match-setting").checked = true;
  $("permission").value = "granted";
  $("library-query").value = "";
  $("agent-query").value = "产品周会";
  $("tool-log").open = false;
  renderCapture();
  showScreen("capture");
});

renderCapture();
