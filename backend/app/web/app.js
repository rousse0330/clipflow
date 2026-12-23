(() => {
  "use strict";

  const STORAGE_KEYS = {
    apiKey: "clipflow_api_key",
    defaultAspect: "clipflow_default_aspect",
    defaultQuality: "clipflow_default_quality",
    recents: "clipflow_recents",
  };

  const ASPECT_LABELS = {
    vertical_blur: { ratio: "9:16", name: "Vertical Difuminado" },
    vertical_crop: { ratio: "9:16", name: "Vertical Recorte" },
    original: { ratio: "16:9", name: "Original" },
    square: { ratio: "1:1", name: "Cuadrado" },
  };

  const ALLOWED_HOSTS = new Set([
    "youtube.com",
    "www.youtube.com",
    "m.youtube.com",
    "music.youtube.com",
    "youtu.be",
    "www.youtu.be",
  ]);

  const VIDEO_ID_RE = /^[A-Za-z0-9_-]{11}$/;

  const state = {
    tab: "create",
    videoInfo: null,
    startSeconds: 0,
    endSeconds: 30,
    aspectRatio: localStorage.getItem(STORAGE_KEYS.defaultAspect) || "vertical_blur",
    quality: localStorage.getItem(STORAGE_KEYS.defaultQuality) || "720p",
    queue: [],
    clips: [],
    filter: "all",
    pollTimer: null,
    apiKey: localStorage.getItem(STORAGE_KEYS.apiKey) || "",
  };

  const $ = (id) => document.getElementById(id);

  function showToast(msg) {
    const el = $("toast");
    el.textContent = msg;
    el.classList.add("show");
    clearTimeout(showToast._t);
    showToast._t = setTimeout(() => el.classList.remove("show"), 2600);
  }

  function formatDuration(sec) {
    const s = Number.isFinite(sec) && sec > 0 ? Math.round(sec) : 0;
    const h = Math.floor(s / 3600);
    const m = Math.floor((s % 3600) / 60);
    const r = s % 60;
    const mm = String(m).padStart(2, "0");
    const ss = String(r).padStart(2, "0");
    return h > 0 ? `${h}:${mm}:${ss}` : `${mm}:${ss}`;
  }

  function parseTimestamp(raw) {
    const text = String(raw || "").trim();
    if (!text) return null;
    const parts = text.split(":");
    if (parts.length === 1) {
      const n = Number(parts[0]);
      return Number.isFinite(n) && n >= 0 ? n : null;
    }
    if (parts.length === 2) {
      const m = Number(parts[0]);
      const s = Number(parts[1]);
      if (!Number.isInteger(m) || m < 0 || !Number.isFinite(s) || s < 0 || s >= 60) return null;
      return m * 60 + s;
    }
    if (parts.length === 3) {
      const h = Number(parts[0]);
      const m = Number(parts[1]);
      const s = Number(parts[2]);
      if (
        !Number.isInteger(h) || h < 0 ||
        !Number.isInteger(m) || m < 0 || m >= 60 ||
        !Number.isFinite(s) || s < 0 || s >= 60
      ) return null;
      return h * 3600 + m * 60 + s;
    }
    return null;
  }

  function formatBytes(bytes) {
    if (!bytes || bytes <= 0) return "—";
    const mb = 1024 * 1024;
    return bytes >= mb ? `${(bytes / mb).toFixed(1)} MB` : `${Math.round(bytes / 1024)} KB`;
  }

  function extractYouTubeId(raw) {
    let cleaned = String(raw || "").trim();
    if (!cleaned) return null;
    if (!/^https?:\/\//i.test(cleaned)) cleaned = "https://" + cleaned;
    try {
      const url = new URL(cleaned);
      const host = url.hostname.toLowerCase();
      if (!ALLOWED_HOSTS.has(host)) return null;
      let id = null;
      if (host === "youtu.be" || host === "www.youtu.be") {
        id = url.pathname.split("/").filter(Boolean)[0] || null;
      } else if (url.pathname === "/watch") {
        id = url.searchParams.get("v");
      } else {
        const parts = url.pathname.split("/").filter(Boolean);
        if (parts.length >= 2 && ["shorts", "live", "embed", "v"].includes(parts[0])) {
          id = parts[1];
        }
      }
      return id && VIDEO_ID_RE.test(id) ? id : null;
    } catch {
      return null;
    }
  }

  function authHeaders() {
    const headers = { "Content-Type": "application/json", Accept: "application/json" };
    if (state.apiKey.trim()) headers["X-API-Key"] = state.apiKey.trim();
    return headers;
  }

  function withToken(path) {
    if (!state.apiKey.trim()) return path;
    const sep = path.includes("?") ? "&" : "?";
    return `${path}${sep}token=${encodeURIComponent(state.apiKey.trim())}`;
  }

  async function apiFetch(path, options = {}) {
    const res = await fetch(path, {
      ...options,
      headers: { ...authHeaders(), ...(options.headers || {}) },
    });
    if (!res.ok) {
      let msg = `Error del servidor (${res.status}).`;
      try {
        const body = await res.json();
        if (body && body.detail) msg = String(body.detail);
      } catch { /* ignore */ }
      if (res.status === 401) {
        msg = "Este servidor requiere Clave API. Agrégala en Ajustes.";
      }
      const err = new Error(msg);
      err.status = res.status;
      throw err;
    }
    if (res.status === 204) return null;
    return res.json();
  }

  function loadRecents() {
    try {
      return JSON.parse(localStorage.getItem(STORAGE_KEYS.recents) || "[]");
    } catch {
      return [];
    }
  }

  function saveRecent(info) {
    const list = loadRecents().filter((x) => x.video_id !== info.video_id);
    list.unshift({
      video_id: info.video_id,
      url: info.url,
      title: info.title,
      channel: info.channel,
      duration_seconds: info.duration_seconds,
      thumbnail_url: info.thumbnail_url,
    });
    localStorage.setItem(STORAGE_KEYS.recents, JSON.stringify(list.slice(0, 6)));
    renderRecents();
  }

  function renderRecents() {
    const container = $("recentSection");
    const listEl = $("recentList");
    const recents = loadRecents();
    if (!recents.length) {
      container.classList.add("hidden");
      return;
    }
    container.classList.remove("hidden");
    listEl.innerHTML = "";
    recents.forEach((entry) => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "recent-item";
      const img = document.createElement("img");
      img.src = entry.thumbnail_url || `https://i.ytimg.com/vi/${entry.video_id}/hqdefault.jpg`;
      img.alt = "";
      const meta = document.createElement("div");
      meta.className = "recent-meta";
      const t = document.createElement("div");
      t.className = "recent-title";
      t.textContent = entry.title;
      const sub = document.createElement("div");
      sub.className = "recent-sub";
      sub.textContent = `${entry.channel} · ${formatDuration(entry.duration_seconds)}`;
      meta.append(t, sub);
      btn.append(img, meta);
      btn.addEventListener("click", () => {
        $("urlInput").value = entry.url;
        onUrlInput();
        analyzeUrl(entry.url);
      });
      listEl.appendChild(btn);
    });
  }

  function switchTab(name) {
    state.tab = name;
    document.querySelectorAll(".tab-panel").forEach((p) => {
      p.classList.toggle("active", p.id === `tab-${name}`);
    });
    document.querySelectorAll(".nav-item").forEach((b) => {
      b.classList.toggle("active", b.dataset.tab === name);
    });
    if (name === "clips") refreshClips();
  }

  function onUrlInput() {
    const val = $("urlInput").value.trim();
    const vid = extractYouTubeId(val);
    $("urlActionBtn").textContent = val ? "Limpiar" : "Pegar";
    $("createError").classList.add("hidden");

    const preview = $("detectedPreview");
    if (vid) {
      $("detectedThumb").src = `https://i.ytimg.com/vi/${vid}/hqdefault.jpg`;
      preview.classList.remove("hidden");
    } else {
      preview.classList.add("hidden");
    }
  }

  async function onUrlActionClick() {
    const input = $("urlInput");
    if (input.value.trim()) {
      input.value = "";
      onUrlInput();
      input.focus();
      return;
    }
    try {
      const text = await navigator.clipboard.readText();
      if (!text) return showToast("El portapapeles está vacío.");
      input.value = text.trim();
      onUrlInput();
    } catch {
      showToast("Mantén presionado el campo y toca Pegar.");
    }
  }

  async function analyzeUrl(overrideUrl) {
    const raw = String(overrideUrl || $("urlInput").value).trim();
    const vid = extractYouTubeId(raw);
    const errBox = $("createError");
    if (!vid) {
      errBox.textContent = "Pega un enlace válido de YouTube (watch, shorts o youtu.be).";
      errBox.classList.remove("hidden");
      return;
    }

    const btn = $("analyzeBtn");
    btn.disabled = true;
    btn.innerHTML = `<span class="spinner"></span><span>Analizando video...</span>`;
    errBox.classList.add("hidden");

    try {
      const info = await apiFetch("/api/info", {
        method: "POST",
        body: JSON.stringify({ url: raw }),
      });
      saveRecent(info);
      openEditor(info);
    } catch (err) {
      errBox.textContent = err.message;
      errBox.classList.remove("hidden");
      if (err.status === 401) {
        setTimeout(() => switchTab("settings"), 600);
      }
    } finally {
      btn.disabled = false;
      btn.innerHTML = `<span>Abrir en editor de clips</span>`;
    }
  }

  function openEditor(info) {
    state.videoInfo = info;
    state.startSeconds = 0;
    state.endSeconds = Math.min(30, info.duration_seconds);
    state.aspectRatio = localStorage.getItem(STORAGE_KEYS.defaultAspect) || "vertical_blur";
    state.quality = localStorage.getItem(STORAGE_KEYS.defaultQuality) || "720p";
    state.queue = [];
    $("clipTitleInput").value = "";

    $("homeCardView").classList.add("hidden");
    $("editorView").classList.remove("hidden");

    $("editorTitle").textContent = info.title;
    $("editorChannel").textContent = `${info.channel} · ${formatDuration(info.duration_seconds)}`;

    // Preview box (thumbnail until tapped)
    renderEditorPreview(info, false);

    // Slider bounds
    $("startRange").max = String(info.duration_seconds);
    $("endRange").max = String(info.duration_seconds);
    syncTimeUI();

    // Chapters
    const chaptersWrap = $("chaptersSection");
    const chaptersRow = $("chaptersRow");
    if (info.chapters && info.chapters.length) {
      chaptersWrap.classList.remove("hidden");
      chaptersRow.innerHTML = "";
      info.chapters.forEach((ch) => {
        const chip = document.createElement("button");
        chip.type = "button";
        chip.className = "chip";
        chip.textContent = `${formatDuration(ch.start_seconds)} · ${ch.title}`;
        chip.addEventListener("click", () => {
          state.startSeconds = ch.start_seconds;
          state.endSeconds = ch.end_seconds;
          $("clipTitleInput").value = ch.title;
          syncTimeUI();
        });
        chaptersRow.appendChild(chip);
      });
    } else {
      chaptersWrap.classList.add("hidden");
    }

    syncAspectAndQualityUI();
    renderQueue();
    window.scrollTo({ top: 0, behavior: "smooth" });
  }

  function closeEditor() {
    state.videoInfo = null;
    $("editorView").classList.add("hidden");
    $("homeCardView").classList.remove("hidden");
    $("editorPreview").innerHTML = "";
  }

  function renderEditorPreview(info, loadIframe) {
    const box = $("editorPreview");
    box.innerHTML = "";
    if (loadIframe) {
      const iframe = document.createElement("iframe");
      const startAt = Math.round(state.startSeconds);
      iframe.src = `https://www.youtube-nocookie.com/embed/${info.video_id}?start=${startAt}&playsinline=1&rel=0&modestbranding=1`;
      iframe.allow = "autoplay; encrypted-media; picture-in-picture";
      iframe.allowFullscreen = true;
      box.appendChild(iframe);
      return;
    }

    const img = document.createElement("img");
    img.src = info.thumbnail_url || `https://i.ytimg.com/vi/${info.video_id}/hqdefault.jpg`;
    img.alt = info.title;
    const overlay = document.createElement("button");
    overlay.type = "button";
    overlay.className = "play-overlay";
    overlay.innerHTML = `<span class="play-circle">▶</span>`;
    overlay.addEventListener("click", () => renderEditorPreview(info, true));
    const badge = document.createElement("span");
    badge.className = "duration-badge";
    badge.textContent = formatDuration(info.duration_seconds);
    box.append(img, overlay, badge);
  }

  function syncTimeUI() {
    if (!state.videoInfo) return;
    const total = Math.max(1, state.videoInfo.duration_seconds);
    state.startSeconds = Math.max(0, Math.min(state.startSeconds, total - 1));
    state.endSeconds = Math.max(state.startSeconds + 1, Math.min(state.endSeconds, total));

    $("startInput").value = formatDuration(state.startSeconds);
    $("endInput").value = formatDuration(state.endSeconds);
    $("durationReadout").textContent = formatDuration(state.endSeconds - state.startSeconds);
    $("startRange").value = String(state.startSeconds);
    $("endRange").value = String(state.endSeconds);
    updateSubmitLabel();
  }

  function syncAspectAndQualityUI() {
    document.querySelectorAll(".aspect-card").forEach((b) => {
      b.classList.toggle("active", b.dataset.aspect === state.aspectRatio);
    });
    document.querySelectorAll(".seg-btn").forEach((b) => {
      b.classList.toggle("active", b.dataset.quality === state.quality);
    });
  }

  function buildDraftSegment() {
    const title = $("clipTitleInput").value.trim();
    const shortName = state.videoInfo.title.split(/\s+/).slice(0, 4).join(" ");
    return {
      title: title || `${shortName} (${formatDuration(state.startSeconds)})`,
      start_seconds: Number(state.startSeconds.toFixed(1)),
      end_seconds: Number(state.endSeconds.toFixed(1)),
      aspect_ratio: state.aspectRatio,
      quality: state.quality,
    };
  }

  function renderQueue() {
    const wrap = $("queueSection");
    const list = $("queueList");
    if (!state.queue.length) {
      wrap.classList.add("hidden");
      updateSubmitLabel();
      return;
    }
    wrap.classList.remove("hidden");
    $("queueCount").textContent = String(state.queue.length);
    list.innerHTML = "";
    state.queue.forEach((seg, idx) => {
      const row = document.createElement("div");
      row.className = "queue-item";
      const left = document.createElement("div");
      const strong = document.createElement("strong");
      strong.textContent = seg.title;
      const span = document.createElement("span");
      const meta = ASPECT_LABELS[seg.aspect_ratio] || { ratio: seg.aspect_ratio };
      span.textContent = `${formatDuration(seg.start_seconds)} → ${formatDuration(seg.end_seconds)} · ${meta.ratio} · ${seg.quality}`;
      left.append(strong, span);
      const rm = document.createElement("button");
      rm.type = "button";
      rm.className = "icon-btn";
      rm.textContent = "×";
      rm.setAttribute("aria-label", "Quitar");
      rm.addEventListener("click", () => {
        state.queue.splice(idx, 1);
        renderQueue();
      });
      row.append(left, rm);
      list.appendChild(row);
    });
    updateSubmitLabel();
  }

  function updateSubmitLabel() {
    const btn = $("submitClipsBtn");
    if (!state.videoInfo) return;
    btn.textContent = state.queue.length
      ? `Procesar ${state.queue.length} ${state.queue.length === 1 ? "clip" : "clips"}`
      : `Crear clip (${formatDuration(state.endSeconds - state.startSeconds)})`;
  }

  async function submitClips() {
    if (!state.videoInfo) return;
    if (!$("rightsCheck").checked) {
      return showToast("Confirma que tienes permiso para recortar este video.");
    }
    const segments = state.queue.length ? state.queue : [buildDraftSegment()];
    const btn = $("submitClipsBtn");
    btn.disabled = true;
    btn.innerHTML = `<span class="spinner"></span><span>Enviando...</span>`;

    try {
      let created;
      if (segments.length === 1) {
        const job = await apiFetch("/api/clips", {
          method: "POST",
          body: JSON.stringify({
            url: state.videoInfo.url,
            rights_confirmed: true,
            ...segments[0],
          }),
        });
        created = [job];
      } else {
        created = await apiFetch("/api/clips/batch", {
          method: "POST",
          body: JSON.stringify({
            url: state.videoInfo.url,
            rights_confirmed: true,
            clips: segments,
          }),
        });
      }
      const newIds = new Set(created.map((c) => c.id));
      state.clips = [...created, ...state.clips.filter((c) => !newIds.has(c.id))];
      closeEditor();
      renderClips();
      syncPolling();
      switchTab("clips");
      showToast(
        created.length === 1 ? "Clip enviado a procesamiento." : `${created.length} clips enviados.`
      );
    } catch (err) {
      showToast(err.message);
    } finally {
      btn.disabled = false;
      updateSubmitLabel();
    }
  }

  function isActiveStatus(status) {
    return status === "queued" || status === "downloading" || status === "processing";
  }

  function syncPolling() {
    const activeCount = state.clips.filter((c) => isActiveStatus(c.status)).length;
    const badge = $("clipsBadge");
    if (activeCount > 0) {
      badge.textContent = String(activeCount);
      badge.classList.remove("hidden");
      if (!state.pollTimer) {
        state.pollTimer = setInterval(refreshClips, 2500);
      }
    } else {
      badge.classList.add("hidden");
      if (state.pollTimer) {
        clearInterval(state.pollTimer);
        state.pollTimer = null;
      }
    }
  }

  async function refreshClips() {
    try {
      state.clips = await apiFetch("/api/clips");
      $("clipsError").classList.add("hidden");
      renderClips();
      syncPolling();
    } catch (err) {
      $("clipsError").textContent = err.message;
      $("clipsError").classList.remove("hidden");
      if (state.pollTimer) {
        clearInterval(state.pollTimer);
        state.pollTimer = null;
      }
    }
  }

  function renderClips() {
    const list = $("clipsList");
    const filtered = state.clips.filter((c) => {
      if (state.filter === "active") return isActiveStatus(c.status);
      if (state.filter === "completed") return c.status === "completed";
      if (state.filter === "failed") return c.status === "failed";
      return true;
    });

    $("filterCountAll").textContent = `Todos (${state.clips.length})`;

    if (!filtered.length) {
      list.innerHTML = `<div class="empty-state">
        <strong>Aún no hay clips aquí</strong>
        <p style="margin:6px 0 0;font-size:13px;">Pega un enlace de YouTube en la pestaña Crear para generar tu primer clip.</p>
      </div>`;
      return;
    }

    list.innerHTML = "";
    filtered.forEach((job) => {
      const card = document.createElement("div");
      card.className = "clip-card";
      const statusColor =
        job.status === "completed"
          ? "var(--success)"
          : job.status === "failed"
          ? "var(--error)"
          : "var(--warning)";

      const ratio = (ASPECT_LABELS[job.aspect_ratio] || { ratio: job.aspect_ratio }).ratio;
      const top = document.createElement("div");
      top.className = "clip-top";

      const thumbBtn = document.createElement("button");
      thumbBtn.type = "button";
      thumbBtn.className = "clip-thumb";
      const img = document.createElement("img");
      img.src = job.thumbnail_url || `https://i.ytimg.com/vi/${job.video_id}/hqdefault.jpg`;
      img.alt = "";
      thumbBtn.appendChild(img);
      if (job.status === "completed") {
        const play = document.createElement("span");
        play.className = "clip-play-mini";
        play.textContent = "▶";
        thumbBtn.appendChild(play);
        thumbBtn.addEventListener("click", () => openPlayerModal(job));
      }

      const info = document.createElement("div");
      info.className = "clip-info";
      const name = document.createElement("div");
      name.className = "clip-name";
      name.textContent = job.title;
      const meta = document.createElement("div");
      meta.className = "clip-meta";
      meta.textContent = `${formatDuration(job.start_seconds)}–${formatDuration(job.end_seconds)} · ${ratio} · ${job.quality}`;
      const statusLine = document.createElement("div");
      statusLine.className = "status-line";
      statusLine.style.color = statusColor;
      statusLine.innerHTML = `<span class="status-dot" style="background:${statusColor}"></span>`;
      const stText = document.createElement("span");
      stText.textContent =
        job.status === "completed"
          ? `Listo · ${formatBytes(job.file_size_bytes)}`
          : job.status_message;
      statusLine.appendChild(stText);

      info.append(name, meta, statusLine);
      top.append(thumbBtn, info);
      card.appendChild(top);

      if (isActiveStatus(job.status)) {
        const track = document.createElement("div");
        track.className = "progress-track";
        const fill = document.createElement("div");
        fill.className = "progress-fill";
        fill.style.width = `${Math.max(8, job.progress || 10)}%`;
        track.appendChild(fill);
        card.appendChild(track);
      }

      if (job.status === "failed" && job.error_message) {
        const errP = document.createElement("div");
        errP.className = "alert alert-error";
        errP.textContent = job.error_message;
        card.appendChild(errP);
      }

      const actions = document.createElement("div");
      actions.className = "btn-row";
      if (job.status === "completed") {
        const dl = document.createElement("a");
        dl.className = "btn btn-secondary";
        dl.href = withToken(job.download_url || `/api/clips/${job.id}/download`);
        dl.setAttribute("download", `${job.id}.mp4`);
        dl.textContent = "Descargar MP4";
        actions.appendChild(dl);

        const shareBtn = document.createElement("button");
        shareBtn.type = "button";
        shareBtn.className = "btn btn-secondary";
        shareBtn.textContent = "Compartir";
        shareBtn.addEventListener("click", () => shareClip(job, shareBtn));
        actions.appendChild(shareBtn);
      }

      const del = document.createElement("button");
      del.type = "button";
      del.className = "btn btn-danger";
      del.style.flex = job.status === "completed" ? "0 0 84px" : "0 0 110px";
      del.textContent = "Eliminar";
      del.addEventListener("click", () => deleteClip(job));
      actions.appendChild(del);

      card.appendChild(actions);
      list.appendChild(card);
    });
  }

  async function shareClip(job, btn) {
    const dlUrl = withToken(job.download_url || `/api/clips/${job.id}/download`);
    if (navigator.canShare) {
      try {
        btn.disabled = true;
        btn.textContent = "...";
        const res = await fetch(dlUrl);
        const blob = await res.blob();
        const file = new File([blob], `clipflow_${job.id}.mp4`, { type: "video/mp4" });
        if (navigator.canShare({ files: [file] })) {
          await navigator.share({ files: [file], title: job.title });
          return;
        }
      } catch (err) {
        if (err && err.name === "AbortError") return;
      } finally {
        btn.disabled = false;
        btn.textContent = "Compartir";
      }
    }
    window.open(dlUrl, "_blank", "noopener");
  }

  async function deleteClip(job) {
    if (!window.confirm(`¿Eliminar "${job.title}"?`)) return;
    try {
      await apiFetch(`/api/clips/${job.id}`, { method: "DELETE" });
      state.clips = state.clips.filter((c) => c.id !== job.id);
      renderClips();
      syncPolling();
      showToast("Clip eliminado.");
    } catch (err) {
      showToast(err.message);
    }
  }

  function openPlayerModal(job) {
    $("modalTitle").textContent = job.title;
    const video = $("modalVideo");
    video.src = withToken(job.preview_url || `/api/clips/${job.id}/preview`);
    $("modalDownload").href = withToken(job.download_url || `/api/clips/${job.id}/download`);
    $("playerModal").classList.add("open");
    video.play().catch(() => {});
  }

  function closePlayerModal() {
    const video = $("modalVideo");
    video.pause();
    video.removeAttribute("src");
    video.load();
    $("playerModal").classList.remove("open");
  }

  async function checkHealth() {
    const box = $("healthResult");
    box.className = "alert alert-warning";
    box.textContent = "Probando conexión...";
    box.classList.remove("hidden");
    try {
      const h = await fetch("/health").then((r) => r.json());
      const ok = h.status === "ok" && h.ffmpeg_available && h.yt_dlp_available;
      box.className = ok ? "alert alert-success" : "alert alert-warning";
      box.textContent =
        `${ok ? "Servidor listo." : "Servidor con advertencias."} ` +
        `ffmpeg: ${h.ffmpeg_available ? "OK" : "Falta"} · ` +
        `yt-dlp: ${h.yt_dlp_available ? h.yt_dlp_version || "OK" : "Falta"} · ` +
        `Auth: ${h.auth_required ? "Clave requerida" : "Abierto"}`;
    } catch {
      box.className = "alert alert-error";
      box.textContent = "No se pudo consultar /health.";
    }
  }

  function init() {
    // Wire tabs
    document.querySelectorAll(".nav-item").forEach((btn) => {
      btn.addEventListener("click", () => switchTab(btn.dataset.tab));
    });

    // Home
    $("urlInput").addEventListener("input", onUrlInput);
    $("urlActionBtn").addEventListener("click", onUrlActionClick);
    $("analyzeBtn").addEventListener("click", () => analyzeUrl());
    $("urlInput").addEventListener("keydown", (e) => {
      if (e.key === "Enter") analyzeUrl();
    });
    $("openSettingsTop").addEventListener("click", () => switchTab("settings"));
    $("installBanner").addEventListener("click", () => $("installModal").classList.add("open"));

    // Hide install banner if already running standalone on iPhone/Android
    const isStandalone =
      window.navigator.standalone === true ||
      window.matchMedia("(display-mode: standalone)").matches;
    if (isStandalone) $("installBanner").classList.add("hidden");

    // Editor
    $("backFromEditor").addEventListener("click", closeEditor);
    $("startRange").addEventListener("input", (e) => {
      const v = Number(e.target.value);
      if (v < state.endSeconds - 1) state.startSeconds = v;
      syncTimeUI();
    });
    $("endRange").addEventListener("input", (e) => {
      const v = Number(e.target.value);
      if (v > state.startSeconds + 1) state.endSeconds = v;
      syncTimeUI();
    });
    $("startInput").addEventListener("change", (e) => {
      const parsed = parseTimestamp(e.target.value);
      if (parsed !== null && parsed >= 0 && parsed < state.endSeconds - 0.5) {
        state.startSeconds = parsed;
      }
      syncTimeUI();
    });
    $("endInput").addEventListener("change", (e) => {
      const parsed = parseTimestamp(e.target.value);
      if (
        parsed !== null &&
        parsed > state.startSeconds + 0.5 &&
        parsed <= state.videoInfo.duration_seconds
      ) {
        state.endSeconds = parsed;
      }
      syncTimeUI();
    });
    document.querySelectorAll(".nudge-btn").forEach((btn) => {
      btn.addEventListener("click", () => {
        const target = btn.dataset.target;
        const delta = Number(btn.dataset.delta);
        if (target === "start") state.startSeconds += delta;
        else state.endSeconds += delta;
        syncTimeUI();
      });
    });
    document.querySelectorAll(".aspect-card").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.aspectRatio = btn.dataset.aspect;
        syncAspectAndQualityUI();
      });
    });
    document.querySelectorAll(".seg-btn").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.quality = btn.dataset.quality;
        syncAspectAndQualityUI();
      });
    });
    $("addToQueueBtn").addEventListener("click", () => {
      if (!state.videoInfo) return;
      state.queue.push(buildDraftSegment());
      $("clipTitleInput").value = "";
      const total = state.videoInfo.duration_seconds;
      if (state.endSeconds + 1 < total) {
        state.startSeconds = state.endSeconds;
        state.endSeconds = Math.min(state.startSeconds + 30, total);
        syncTimeUI();
      }
      renderQueue();
      showToast(`Agregado a la cola (${state.queue.length}).`);
    });
    $("submitClipsBtn").addEventListener("click", submitClips);

    // Clips filters
    document.querySelectorAll("#clipsFilters .chip").forEach((chip) => {
      chip.addEventListener("click", () => {
        state.filter = chip.dataset.filter;
        document.querySelectorAll("#clipsFilters .chip").forEach((c) => {
          c.classList.toggle("active", c === chip);
        });
        renderClips();
      });
    });
    $("refreshClipsBtn").addEventListener("click", refreshClips);

    // Settings
    $("apiKeyInput").value = state.apiKey;
    $("defaultAspectSelect").value = state.aspectRatio;
    $("defaultQualitySelect").value = state.quality;
    $("saveSettingsBtn").addEventListener("click", () => {
      state.apiKey = $("apiKeyInput").value.trim();
      localStorage.setItem(STORAGE_KEYS.apiKey, state.apiKey);
      localStorage.setItem(STORAGE_KEYS.defaultAspect, $("defaultAspectSelect").value);
      localStorage.setItem(STORAGE_KEYS.defaultQuality, $("defaultQualitySelect").value);
      state.aspectRatio = $("defaultAspectSelect").value;
      state.quality = $("defaultQualitySelect").value;
      showToast("Ajustes guardados.");
      refreshClips();
    });
    $("testHealthBtn").addEventListener("click", checkHealth);

    // Modals
    $("closePlayerBtn").addEventListener("click", closePlayerModal);
    $("playerModal").addEventListener("click", (e) => {
      if (e.target === $("playerModal")) closePlayerModal();
    });
    $("closeInstallBtn").addEventListener("click", () =>
      $("installModal").classList.remove("open")
    );
    $("installModal").addEventListener("click", (e) => {
      if (e.target === $("installModal")) $("installModal").classList.remove("open");
    });

    renderRecents();
    refreshClips();

    if ("serviceWorker" in navigator) {
      navigator.serviceWorker.register("/sw.js").catch(() => {});
    }
  }

  document.addEventListener("DOMContentLoaded", init);
})();
