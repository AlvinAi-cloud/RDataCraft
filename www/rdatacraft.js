(function () {
  const native = !!window.webkit?.messageHandlers?.rdatacraft;
  const post = (body) => { if (native) window.webkit.messageHandlers.rdatacraft.postMessage(body); };
  let announced = false, documentDirty = false;
  window.addEventListener("beforeunload", e => { if (!native && documentDirty) { e.preventDefault(); e.returnValue = ""; } });
  const input = (name, value) => Shiny.setInputValue(name, { ...value, nonce: Date.now() }, { priority: "event" });

  let grid = null, anchor = null, pastePending = null, pasted = null;
  let gridArmed = false, clipboardTarget = null;
  const gridScroll = new Map();
  function gridStatus(message) { const el = document.getElementById("grid_selection"); if (el) el.textContent = message; }
  function selectedCell() {
    if (!grid || anchor?.sheet !== grid.sheet) return null;
    return grid.table.table().body().rows[anchor.row - 1]?.cells[anchor.column - 1];
  }
  function gridIsOpen() {
    return document.body.classList.contains("document-open") && document.querySelector("#nav_data.active") &&
      !document.querySelector("dialog[open],.modal.show,.modal.in,.shiny-modal");
  }
  function canPaste() {
    const target = document.activeElement, cell = selectedCell();
    if (!cell?.isConnected || !cell.clientWidth || !gridIsOpen()) return false;
    return cell.contains(target) || (gridArmed && (target === document.body || target === clipboardTarget));
  }
  function clearRange() {
    if (!pasted) return;
    pasted = null;
    document.querySelectorAll("#data_grid td.grid-pasted").forEach(td => td.classList.remove("grid-pasted"));
  }
  function markRange() {
    if (!pasted || pasted.token !== grid?.token || pasted.sheet !== grid.sheet) return;
    const cell = selectedCell();
    if (!cell?.isConnected || cell.classList.contains("grid-pasted")) return;
    const rows = grid.table.table().body().rows;
    for (let r = pasted.row - 1; r < pasted.row - 1 + pasted.rows; r++) {
      const cells = rows[r]?.cells;
      if (!cells) break;
      for (let c = pasted.column - 1; c < pasted.column - 1 + pasted.columns; c++)
        cells[c]?.classList.add("grid-pasted");
    }
    gridStatus(pasted.message);
  }
  function selectCell(cell, focus = true) {
    if (!grid) return;
    const index = grid.table.cell(cell).index();
    if (!index) return;
    // Ordering, filtering and paging are disabled: each row keeps its source index.
    if (anchor?.row !== index.row + 1 || anchor?.column !== index.column + 1) clearRange();
    anchor = {sheet: grid.sheet, row: index.row + 1, column: index.column + 1};
    document.querySelectorAll("#data_grid td.grid-anchor").forEach(el => {el.classList.remove("grid-anchor"); el.tabIndex = -1;});
    cell.classList.add("grid-anchor"); cell.tabIndex = 0;
    if (focus) gridArmed = true;
    gridStatus(pasted?.token === grid.token ? pasted.message :
      "Row " + anchor.row + " · Column " + anchor.column + " · " +
      (/Mac/.test(navigator.platform) ? "⌘V" : "Ctrl+V") + " to paste");
    if (focus && !cell.querySelector("input,textarea")) {
      cell.focus({preventScroll: true});
      revealGridCell(cell);
    }
  }
  function revealGridCell(cell) {
    if (!grid || !cell?.isConnected) return;
    const scroller = cell.closest(".dataTables_scrollBody");
    if (!scroller?.clientHeight) return;
    const box = scroller.getBoundingClientRect(), target = cell.getBoundingClientRect();
    // Include the actual scroll area (excluding scrollbars). A fractional offset
    // can leave a sliver of the active row underneath the horizontal scrollbar.
    if (target.bottom > box.top + scroller.clientHeight)
      scroller.scrollTop += Math.ceil(target.bottom - box.top - scroller.clientHeight);
    if (target.top < box.top) scroller.scrollTop -= Math.ceil(box.top - target.top);
    if (target.right > box.left + scroller.clientWidth)
      scroller.scrollLeft += Math.ceil(target.right - box.left - scroller.clientWidth);
    if (target.left < box.left) scroller.scrollLeft -= Math.ceil(box.left - target.left);
    gridScroll.set(grid.sheet, {top: scroller.scrollTop, left: scroller.scrollLeft});
    // The sheet itself can extend below the workspace on short displays.
    const content = scroller.closest(".content");
    if (!content || !document.querySelector("#nav_data.active")) return;
    const frame = content.getBoundingClientRect(), current = cell.getBoundingClientRect();
    if (current.bottom > frame.bottom) content.scrollTop += Math.ceil(current.bottom - frame.bottom) + 10;
    else if (current.top < frame.top) content.scrollTop -= Math.ceil(frame.top - current.top) + 10;
  }
  function pasteGrid(text) {
    if (!canPaste()) return false;
    // A settings refresh may redraw an unchanged table. Use the server's
    // sheet/token check to reject stale data, even mid-redraw.
    if (pastePending) {gridStatus("Finishing the previous paste…"); return true;}
    // Discard an uncommitted inline editor before applying the rectangular block.
    // Removing its blur listener prevents an extra cell edit racing the paste.
    $("#data_grid td input,#data_grid td textarea").each(function () {
      const cell = this.closest("td"); $(this).off("blur");
      cell.textContent = grid.table.cell(cell).data();
    });
    const scroller = grid.table.table().container().querySelector(".dataTables_scrollBody");
    if (scroller) gridScroll.set(grid.sheet, {top: scroller.scrollTop, left: scroller.scrollLeft});
    clearRange();
    pastePending = {...anchor, generation: grid.generation};
    gridArmed = true;
    selectedCell()?.focus({preventScroll: true});
    gridStatus("Pasting cells…");
    input("grid_paste", {...pastePending, token: grid.token, text,
      headers: document.getElementById("grid_paste_headers").value});
    return true;
  }
  window.RDataCraftGrid = {
    bind(table, identity) {
      grid?.disconnect?.();
      const newStudy = grid?.generation !== identity.generation;
      if (newStudy) gridScroll.clear();
      if (newStudy || grid?.sheet !== identity.sheet) {
        anchor = pastePending = pasted = null;
        gridArmed = false;
        document.getElementById("grid_paste_headers").value = "auto";
      }
      grid = {table, ...identity};
      if (pasted && pasted.token !== grid.token) pasted = null;
      if (!anchor) gridStatus("Click a cell to paste");
      const scroller = table.table().container().querySelector(".dataTables_scrollBody");
      if (!scroller) return;
      let frame = null, drawing = false;
      const isCurrent = () => grid.table === table && scroller.isConnected;
      const remember = () => {
        if (isCurrent() && !drawing && !grid.replacing && scroller.clientHeight)
          gridScroll.set(grid.sheet, {top:scroller.scrollTop,left:scroller.scrollLeft});
      };
      function restore() {
        if (!isCurrent() || !scroller.clientHeight || !table.rows().count()) return;
        const position = gridScroll.get(grid.sheet);
        if (position) {
          scroller.scrollTop = position.top;
          scroller.scrollLeft = position.left;
        }
        if (!anchor && grid.blank) {
          anchor = {sheet: grid.sheet, row: 1, column: 1};
          gridArmed = true;
        }
        if (!anchor) return;
        const cell = selectedCell();
        if (!cell || cell.classList.contains("dataTables_empty")) {
          anchor = null;
          gridArmed = false;
          gridStatus("Click a cell to paste");
          return;
        }
        if (!cell.classList.contains("grid-anchor")) selectCell(cell, false);
        if (gridArmed && document.activeElement === document.body && gridIsOpen())
          cell.focus({preventScroll: true});
        markRange();
        revealGridCell(cell);
      }
      function draw() {
        if (!isCurrent()) return;
        drawing = true;
        $(table.table().body()).find("td").attr("tabindex", "-1");
        // WebKit can suspend animation frames for a background window. Restore
        // synchronously as well as after DataTables' subsequent sizing passes.
        restore();
        if (frame !== null) cancelAnimationFrame(frame);
        frame = requestAnimationFrame(() => {
          frame = null;
          restore();
          drawing = false;
        });
      }
      const sizing = new ResizeObserver(restore);
      sizing.observe(scroller);
      sizing.observe(table.table().body());
      grid.disconnect = () => {
        sizing.disconnect();
        if (frame !== null) cancelAnimationFrame(frame);
        scroller.removeEventListener("scroll",remember);
        table.off("draw.dt.rdatacraft",draw);
      };
      scroller.addEventListener("scroll",remember);
      table.on("draw.dt.rdatacraft", draw);
      draw();
    },
    renameHeader(button) {
      if(!grid || button.querySelector("input")) return;
      const source={sheet:grid.sheet,token:grid.token}, original=button.querySelector("span")?.textContent || button.textContent;
      const savedMarkup=button.innerHTML;
      const field=document.createElement("input");field.type="text";field.value=original;field.maxLength=100;field.className="column-name-editor";
      field.setAttribute("aria-label","Column name");let done=false,cancel=false;
      function finish(){if(done)return;done=true;button.innerHTML=savedMarkup;
        if(!cancel && field.value.trim()!==original) {input("rename_column",{...source,column:Number(button.dataset.renameColumn),name:field.value});gridStatus("Renaming column…");}}
      field.addEventListener("click",e=>e.stopPropagation());
      field.addEventListener("keydown",e=>{e.stopPropagation();if(e.key==="Enter" || e.key==="Escape"){e.preventDefault();cancel=e.key==="Escape";finish();}});
      field.addEventListener("blur",finish);button.replaceChildren(field);field.focus();field.select();
    },
    canPaste,
    pasteNative: pasteGrid,
    noText() {
      if (document.activeElement === clipboardTarget) selectedCell()?.focus({preventScroll: true});
      gridStatus("Copy cells or text before pasting.");
    }
  };

  window.RDataCraftDesktop = {
    pasteText(text) {
      const field=document.activeElement;
      if(!field?.matches('textarea,input[type=text],input[type=search],input:not([type])') || field.readOnly || field.disabled) return false;
      // WebKit's responder fallback may not paste into a textarea in a background
      // desktop window. Insert into the actual focused field, preserving selection.
      if(!document.execCommand('insertText',false,text)) field.setRangeText(text,field.selectionStart,field.selectionEnd,'end');
      field.dispatchEvent(new Event('input',{bubbles:true}));
      field.dispatchEvent(new Event('change',{bubbles:true}));
      return true;
    },
    receive(message) {
      switch (message.type) {
        case "command": return command(message.name);
        case "ai-status": case "ai-result": return window.RDataCraftAssistant?.receive(message);
        case "examples": return input("show_examples", { });
        case "open": return input("desktop_open_project", { path: message.path });
        case "import": return input("desktop_import_data", { path: message.path });
        case "prism": return input("desktop_import_prism", {path:message.path});
        case "saved": return input("desktop_saved", { path: message.path });
        case "new": return input("desktop_action", { name: "new" });
        case "vector-result": return window.dispatchEvent(new CustomEvent("rdatacraft-vector-result",{detail:message}));
      }
    }
  };

  function click(id) { document.getElementById(id)?.click(); }
  function command(name) {
    if (name === "undo" || name === "redo") {
      if (document.activeElement?.matches('input:not([type=checkbox]),textarea,[contenteditable=true]')) document.execCommand(name);
      else if (document.querySelector("#nav_figure.active")) click(name+"_graph");
      else if (document.querySelector("#nav_layout.active")) click(name+"_layout");
      else if (document.querySelector("#nav_data.active")) { const button = document.getElementById(name + "_data"); if (button && !button.disabled) button.click(); }
      return;
    }
    if (name === "check-updates") return Shiny.setInputValue("check_updates",Date.now(),{priority:"event"});
    if (name === "power") return Shiny.setInputValue("power_open",Date.now(),{priority:"event"});
    if (name === "advanced") return Shiny.setInputValue("advanced_open",Date.now(),{priority:"event"});
    if (name === "examples") return input("show_examples", {});
    if (name === "help") return input("show_help", {});
    if (name === "pca-guide") return input("show_pca_guide", {});
    if (name === "ai-accounts") return Shiny.setInputValue("assistant_connection",Date.now(),{priority:"event"});
    if (name === "assistant") return window.RDataCraftAssistant?.toggle();
    if (name === "create") return document.getElementById("create_dialog").showModal();
    if (["data", "analysis", "figure", "layout", "project"].includes(name)) return click("nav_" + name);
    if (name === "save") return click("save_project");
    if (name === "export" || name === "export-svg") return click("export_svg");
    if (name === "export-pdf") return click("export_pdf");
    if (name.startsWith("export-layout-")) return click("export_layout_" + name.slice("export-layout-".length));
    if (name === "export-png") return click("export_png");
    if (name === "copy-vector") return click("copy_vector");
    if (name === "inspector") {
      const graphActive=!!document.querySelector("#nav_figure.active");
      if(!graphActive) {click("nav_figure");document.body.classList.remove("inspector-hidden");}
      const hidden = graphActive ? document.body.classList.toggle("inspector-hidden") : false;
      document.querySelector('[data-command="inspector"]')?.setAttribute("aria-pressed", String(!hidden));
      window.dispatchEvent(new Event("resize"));
      return;
    }
    if (native) return post({ type: "command", name });
    if (name === "open") return click("open_project");
    if (name === "import") return click("import_data");
    if (name === "new") {
      const url = new URL(window.location.href);
      url.search = ""; url.hash = ""; url.searchParams.set("rdatacraft_new_study", "1");
      const study = window.open(url.href, "_blank", "width=1320,height=870");
      if (study) study.opener = null;
      else window.alert("Allow pop-up windows for this local app, then choose New study again.");
    }
  }

  $(function () {
    $(document).on("shiny:recalculating", "#data_grid", () => {
      if (!grid) return;
      grid.replacing = true;
    });
    Shiny.addCustomMessageHandler("rdatacraft-welcome", (open) => { document.body.classList.toggle("document-open", open); document.querySelectorAll('.create-choice[data-create="view"],.create-choice[data-create="layout"],.create-choice[data-create="duplicate"]').forEach(b => b.disabled = !open); document.querySelectorAll('[data-command="save"],[data-command="export"],[data-command="data"],[data-command="analysis"],[data-command="figure"],[data-command="inspector"],[data-command="layout"]').forEach(b => b.disabled = !open); });
    document.body.dataset.runtime = native ? "desktop" : "browser";
    $("#nav_data").addClass("active");
    document.querySelectorAll("[data-command]").forEach(button => {
      button.addEventListener("click", () => command(button.dataset.command));
    });
    const chooser = document.getElementById("create_dialog");
    document.getElementById("close_create").addEventListener("click", () => chooser.close());
    document.querySelectorAll("[data-create]").forEach(button => button.addEventListener("click", () => {
      chooser.close();
      const target = button.dataset.create;
      if (target === "worksheet") click("new_worksheet");
      else if (target === "view") click("new_view");
      else if (target === "duplicate") click("duplicate_worksheet");
      else if (target === "layout") command("layout");
      else command("new");
    }));
    document.addEventListener("click", event => {
      const header=event.target.closest("[data-rename-column]");if(header){event.preventDefault();window.RDataCraftGrid.renameHeader(header);return;}
      const remove=event.target.closest("[data-delete-table]");if(remove){event.preventDefault();event.stopPropagation();input("delete_named_table",{sheet:remove.dataset.deleteTable});return;}
      const choice=event.target.closest("[data-gallery-graph]");if(choice){input("graph_choice",{graph:choice.dataset.galleryGraph});return;}
      const name = event.target.closest("[data-rename-table]");
      if (name) {event.preventDefault(); event.stopPropagation(); editTableName(name); return;}
      const button = event.target.closest("button[data-sheet]");
      if (button) input("navigate_sheet", {table: button.dataset.sheet, view: button.dataset.view, page: button.dataset.page});
    });
    function editTableName(button) {
      const field = document.createElement("input"), original = button.textContent;
      field.type = "text"; field.className = "table-name-editor"; field.maxLength = 100;
      field.setAttribute("aria-label", "Data table name"); field.dataset.table = button.dataset.renameTable;
      field.value = original; let cancelled = false, finished = false;
      function finish() {
        if (finished) return; finished = true;
        const value = cancelled ? original : field.value;
        button.textContent = value; field.replaceWith(button);
        if (!cancelled && value !== original) input("rename_table", {table: button.dataset.renameTable, name: value});
      }
      field.addEventListener("click", event => {event.preventDefault(); event.stopPropagation();});
      field.addEventListener("blur", finish);
      field.addEventListener("keydown", event => {
        event.stopPropagation();
        if (event.key === "Enter" || event.key === "Escape") {
          event.preventDefault(); cancelled = event.key === "Escape"; finish(); button.focus({preventScroll:true});
        }
      });
      button.replaceWith(field); field.focus({preventScroll:true}); field.select();
    }
    Shiny.addCustomMessageHandler("rdatacraft-table-name", result => {
      document.querySelectorAll("[data-rename-table]").forEach(button => {
        if (button.dataset.renameTable === result.table) {button.textContent = result.name; button.setAttribute("aria-label", "Rename data table " + result.name);}
      });
    });
    document.addEventListener("click", event => {
      const cell = event.target.closest("#data_grid tbody td");
      if (cell && !event.target.matches("input,textarea")) {clearRange(); selectCell(cell);}
    });
    document.getElementById("grid_paste_headers").addEventListener("change", () => {
      const cell = selectedCell();
      if (cell) {clearRange(); selectCell(cell);}
    });
    document.addEventListener("focusin", event => {
      if (event.target === clipboardTarget) return;
      const cell = event.target.closest("#data_grid tbody td");
      gridArmed = !!cell;
      if (cell) selectCell(cell, false);
    });
    document.addEventListener("paste", event => {
      if (!event.clipboardData || !canPaste()) return;
      const data = event.clipboardData, formats = Array.from(data.types || []);
      // Never interpret an image or a file as an empty measurement.
      event.preventDefault();
      const tsv = data.getData("text/tab-separated-values");
      const text = tsv || data.getData("text/plain");
      if (text || formats.includes("text/plain") || formats.includes("text/tab-separated-values"))
        pasteGrid(text);
      else window.RDataCraftGrid.noText();
    });
    document.addEventListener("keydown", event => {
      // Some web views only dispatch a paste event to an editable target.
      // Keep the system shortcut intact and consume only the resulting event.
      if (!event.metaKey && ((event.ctrlKey && event.key.toLowerCase() === "v") ||
          (event.shiftKey && event.key === "Insert")) && !event.altKey && !clipboardTarget &&
          (event.target === document.body || event.target.matches("#data_grid td")) && canPaste()) {
        const target = document.createElement("textarea"), cell = selectedCell();
        target.tabIndex = -1;
        target.className = "grid-clipboard-target";
        target.setAttribute("aria-label", "Paste into selected cells");
        clipboardTarget = target;
        const cleanup = () => {
          if (clipboardTarget !== target) return;
          if (document.activeElement === target && cell.isConnected) cell.focus({preventScroll: true});
          target.remove();
          clipboardTarget = null;
        };
        target.addEventListener("paste", () => setTimeout(cleanup, 0), {once:true});
        document.body.appendChild(target);
        target.focus({preventScroll: true});
        setTimeout(cleanup, 1000);
        return;
      }
      if (!grid || !event.target.matches("#data_grid td")) return;
      const moves = {ArrowDown: [1, 0], ArrowUp: [-1, 0], ArrowLeft: [0, -1], ArrowRight: [0, 1]};
      const move = moves[event.key]; if (!move || event.metaKey || event.ctrlKey) return;
      const index = grid.table.cell(event.target).index();
      const row = index.row + move[0], col = index.column + move[1];
      const cell = row >= 0 && row < grid.table.rows().count() && col >= 0 && col < grid.table.columns().count()
        ? grid.table.cell(row, col).node() : null;
      if (cell) {event.preventDefault(); selectCell(cell);}
    });
    Shiny.addCustomMessageHandler("rdatacraft-paste-result", result => {
      const request = pastePending;
      if (!request || request.sheet !== result.sheet || request.generation !== result.generation) return;
      pastePending = null;
      if (result.ok) document.getElementById("grid_paste_headers").value = "auto";
      if (request.row !== anchor?.row || request.column !== anchor.column) return;
      gridStatus(result.message);
      if (result.ok) {
        // The Shiny response can arrive before or after DataTables redraws.
        pasted = result;
        markRange();
      }
    });
    function revealCurrentSheet() {
      const navigator = document.getElementById("project_navigator");
      const selected = navigator?.querySelector('[aria-current="page"]');
      if (!selected) return;
      const box = navigator.getBoundingClientRect(), item = selected.getBoundingClientRect();
      if (item.bottom > box.bottom) navigator.scrollTop += item.bottom - box.bottom + 8;
      else if (item.top < box.top) navigator.scrollTop += item.top - box.top - 8;
    }
    new MutationObserver(() => setTimeout(revealCurrentSheet, 0)).observe(document.querySelector(".sidebar"), {childList: true, subtree: true});
    $(document).on("shiny:idle", revealCurrentSheet);
    new ResizeObserver(revealCurrentSheet).observe(document.getElementById("project_navigator"));
    document.getElementById("navigator_search").addEventListener("input", event => {
      Shiny.setInputValue("navigator_query", event.target.value, {priority: "event"});
    });
    document.addEventListener("keydown", event => {
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "z" &&
          !event.target.matches('input,textarea,[contenteditable=true]') && !document.querySelector("dialog[open],.modal.show")) {
        event.preventDefault(); command(event.shiftKey ? "redo" : "undo");
      }
    });
    Shiny.addCustomMessageHandler("rdatacraft-history", state => {
      for (const kind of ["undo", "redo"]) {
        const button = document.getElementById(kind + "_data");
        button.disabled = !state[kind];
        button.title = state[kind] ? kind + " " + state[kind + "_label"] : "No data edit to " + kind;
      }
    });
    let figureSize = {width: 3, height: 3};
    const viewport = document.getElementById("figure_viewport"), stage = document.getElementById("figure_stage"), figure = document.getElementById("figure");
    const zoomControl = document.getElementById("figure_zoom");
    let zoomBeforeDock = null, dockZoomChanged = false;
    function resizeFigure() {
      const docked = document.body.classList.contains("assistant-open");
      if (!docked) {
        if (zoomBeforeDock !== null) zoomControl.value = zoomBeforeDock;
        zoomBeforeDock = null;
        dockZoomChanged = false;
      }
      if (!viewport.clientWidth) return;
      const width = figureSize.width * 96, height = figureSize.height * 96;
      const availableWidth = Math.max(1,viewport.clientWidth - 48);
      const availableHeight = Math.max(152, Math.min(640, window.innerHeight - viewport.getBoundingClientRect().top - 24) - 48);
      // Preserve physical/export size and undo automatic zoom on undock.
      // An explicit user selection always wins, even after further resizing.
      if (docked && !dockZoomChanged && zoomControl.value !== "fit") {
        const requested = zoomControl.value === "200" ? 2 : 1;
        if (width * requested > availableWidth || height * requested > availableHeight) {
          zoomBeforeDock = zoomControl.value;
          zoomControl.value = "fit";
        }
      }
      const fit = zoomControl.value === "fit";
      const scale = fit ? Math.min(availableWidth / width, availableHeight / height, 1) : (zoomControl.value === "200" ? 2 : 1);
      figure.style.width = width + "px"; figure.style.height = height + "px";
      figure.style.transform = `scale(${scale})`;
      stage.style.width = width * scale + "px"; stage.style.height = height * scale + "px";
      viewport.style.height = fit ? height * scale + 48 + "px" : Math.min(height * scale + 48, Math.max(360, window.innerHeight * 0.7)) + "px";
      document.getElementById("figure_dimensions").textContent = `${figureSize.width.toFixed(2)} × ${figureSize.height.toFixed(2)} in · ${Math.round(scale * 100)}%`;
      stage.dataset.scale = scale; stage.dataset.widthIn = figureSize.width; stage.dataset.heightIn = figureSize.height;
    }
    zoomControl.addEventListener("change", () => {
      zoomBeforeDock = null;
      dockZoomChanged = document.body.classList.contains("assistant-open");
      resizeFigure();
    });
    document.getElementById("show_docked_settings").addEventListener("click", () => {
      const settings = document.getElementById("figure_settings");
      settings.scrollIntoView({block:"start"});
      settings.focus({preventScroll:true});
    });
    new ResizeObserver(resizeFigure).observe(viewport);
    window.addEventListener("resize", resizeFigure);
    $(document).on("shiny:idle", resizeFigure);
    for (const dimension of ["width", "height"]) {
      const field = document.getElementById("figure_" + dimension + "_in");
      field.addEventListener("change", () => {
        const inches = Number(field.value), max = dimension === "width" ? 400/25.4 : 300/25.4;
        if (!field.value || !Number.isFinite(inches) || inches < 1 || inches > max) {
          field.setCustomValidity(`Enter a size from 1 to ${max.toFixed(2)} inches.`); field.reportValidity(); return;
        }
        field.setCustomValidity("");
        const internal = document.getElementById(dimension);
        internal.value = String(inches * 25.4); internal.dispatchEvent(new Event("change", {bubbles: true}));
      });
    }
    Shiny.addCustomMessageHandler("rdatacraft-figure-size", size => {
      figureSize = size;
      for (const dimension of ["width", "height"]) {
        const field = document.getElementById("figure_" + dimension + "_in");
        if (field !== document.activeElement) {field.value = Number(size[dimension].toFixed(4)); field.setCustomValidity("");}
      }
      resizeFigure();
    });
    // Toolbar height can change with text scaling, platform fonts or wrapping.
    const commands = document.querySelector(".commandbar");
    const syncHeader = () => {
      const h = Math.ceil(commands.getBoundingClientRect().bottom);
      if (h > 0) document.documentElement.style.setProperty("--chrome-height", h + "px");
    };
    new ResizeObserver(syncHeader).observe(commands);
    syncHeader();

    const analysisNav = document.querySelector(".analysis-jumps");
    analysisNav.addEventListener("click", event => {
      const jump = event.target.closest("button[data-analysis-jump]")?.dataset.analysisJump;
      if (!jump) return;
      const section = document.getElementById("analysis-" + jump);
      const content = section.closest(".content");
      section.tabIndex = -1;
      section.focus({preventScroll:true});
      content.scrollTop = jump === "setup" ? 0 :
        content.scrollTop + section.getBoundingClientRect().top - content.getBoundingClientRect().top - 12;
    });
    const exportAnalysis = document.getElementById("export_repro");
    exportAnalysis.addEventListener("click", event => {
      if (exportAnalysis.getAttribute("aria-disabled") === "true") {
        event.preventDefault();
        event.stopImmediatePropagation();
      }
    }, true);
    Shiny.addCustomMessageHandler("rdatacraft-calculation", state => {
      const busy = !!(state.fitting || state.running);
      exportAnalysis.setAttribute("aria-disabled",String(busy));
      exportAnalysis.tabIndex = busy ? -1 : 0;
      exportAnalysis.title = busy ? "Wait for calculations to finish" : "Download the table, results and R script as a ZIP";
      document.getElementById("review_analysis").disabled = busy;
      document.getElementById("analysis_tools").disabled = !!state.running;
    });

    // Never accept edits to inherited values the server would discard.
    function syncConstraint(row) {
      const option = row.querySelector("input[id$='_override']");
      if (!option) return;
      row.querySelectorAll("input[type='text']").forEach(field => {
        field.disabled = !option.checked;
        field.title = option.checked ? "" : "Select Override to enter a group-specific value";
        if (!option.checked) field.value = field.dataset.inherited || "";
      });
    }
    $(document).on("change", "#constraint_fields input[id$='_override']", function () {
      syncConstraint(this.closest("tr"));
    });
    $(document).on("shiny:bound", "#constraint_fields input[id$='_override']", function () {
      syncConstraint(this.closest("tr"));
    });
    const syncScope = () => {
      const scope = document.getElementById("fit_scope").selectize;
      const global = document.getElementById("fit_mode").value === "global";
      if (!scope) return;
      if (global) scope.lock(); else scope.unlock();
      scope.$control.attr("title",global ? "Shared fitting uses all Y series. Choose Independent fits to select one." : "");
      scope.$control.attr("aria-disabled",String(global));
    };
    $(document).on("change", "#fit_mode", syncScope);
    $(document).on("shiny:idle", syncScope);
    const study = document.getElementById("study_name");
    let acceptedName = study.value;
    study.addEventListener("focus", () => { study.select(); });
    study.addEventListener("blur", () => {
      if (study.value !== acceptedName) input("rename_study", {name: study.value});
    });
    study.addEventListener("keydown", event => {
      if (event.key === "Enter") { event.preventDefault(); study.blur(); }
      else if (event.key === "Escape") { event.preventDefault(); study.value = acceptedName; study.blur(); }
    });
    Shiny.addCustomMessageHandler("rdatacraft-study-name", name => { acceptedName = name; study.value = name; });
    Shiny.addCustomMessageHandler("rdatacraft-page", function (page) {
      analysisNav.hidden = page !== "analysis";
      $(".nav-item").removeClass("active").removeAttr("aria-current");
      $("#nav_" + page).addClass("active").attr("aria-current", "page");
      document.querySelector('[data-command="inspector"]')?.setAttribute("aria-pressed",String(page === "figure" && !document.body.classList.contains("inspector-hidden")));
      window.scrollTo({ top: 0, behavior: "auto" });
      document.querySelector(".content")?.scrollTo({ top: 0, behavior: "auto" });
    });
    Shiny.addCustomMessageHandler("rdatacraft-document", body => { documentDirty = !!body.dirty; post({ type: "document", ...body }); });
    $(document).on("shiny:idle", function () {
      if (!announced) { announced = true; post({ type: "ready" }); }
    });
    window.addEventListener("error", event => post({ type: "error", message: String(event.message) }));
  });
})();

$(document).on('shiny:connected', function () {
  Shiny.addCustomMessageHandler('rdatacraft-sheet', function (id) {
    [['data', id], ['analysis', id.replace('D', 'R')], ['figure', id.replace('D', 'G')]].forEach(function (entry) {
      const el = document.querySelector('#nav_' + entry[0] + ' .nav-number');
      if (el) el.textContent = entry[1];
    });
  });
});
