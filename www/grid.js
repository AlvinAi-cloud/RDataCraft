// The worksheet has one source-ordered, unpaged DataTables body. Keep a fixed
// starting cell for Shift selection and independently track the moving corner.
(function () {
  const $id = id => document.getElementById(id);
  const input = (name, value) => Shiny.setInputValue(name, {...value, nonce: Date.now()}, {priority:"event"});
  const positions = new Map();
  let saveRequested, draftDirty = false;
  let lastPaste;
  let grid, anchor, tip, wholeRows = false, columnOrigin, painted, drag, editor, pending;
  let armed = false, clipboardTarget, activeCell, selectionRevision = 0;
  const body = () => grid?.table.table().body();
  const cellAt = point => point && body()?.rows[point.row - 1]?.cells[point.column - 1];
  const at = cell => ({row: cell.parentNode.sectionRowIndex + 1, column: cell.cellIndex + 1});
  const same = (a,b) => a?.row === b?.row && a?.column === b?.column;
  const width = () => body().rows[0]?.cells.length || 0;
  const height = () => body().rows.length;
  function setDraftDirty(changed) {
    if (draftDirty === changed) return;
    draftDirty = changed;
    window.dispatchEvent(new CustomEvent("rdatacraft-grid-dirty",{detail:changed}));
  }
  const status = message => { $id("grid_selection").textContent = message; };
  function gridIsOpen() {
    return document.body.classList.contains("document-open") && document.querySelector("#nav_data.active") &&
      !document.querySelector("dialog[open],.modal.show,.modal.in,.shiny-modal");
  }
  function canPaste() {
    const target = document.activeElement, cell = cellAt(anchor);
    if (!cell?.isConnected || !cell.clientWidth || !gridIsOpen()) return false;
    return cell.contains(target) || (armed && (target === document.body || target === clipboardTarget));
  }
  function bounds() {
    if (!anchor || !tip) return null;
    return {row:columnOrigin ? 1 : Math.min(anchor.row,tip.row), column:wholeRows ? 1 : Math.min(anchor.column,tip.column),
      rows:columnOrigin ? height() : Math.abs(tip.row-anchor.row)+1, columns:wholeRows ? width() : Math.abs(tip.column-anchor.column)+1};
  }
  // The server supplies the structural limits for this particular worksheet.
  // A shared XY heading spans all replicate subcolumns, even in a reverse drag.
  function columnLimits(b) {
    const {fixed,unit,minimum} = grid.rules;
    const end = b.column + b.columns - 1, locked = fixed === width();
    const count = grid.layout === "xy" ? unit * Math.max(1,
      Math.ceil((end-fixed)/unit) - Math.floor(Math.max(0,b.column-1-fixed)/unit)) : b.columns;
    const full = width() + count > 50;
    const reason = locked ? "This layout has fixed columns." :
      b.column <= fixed ? (grid.layout === "xy" ? "Keep the X column." : "Keep required columns.") :
      (b.column-1-fixed)%unit || b.columns%unit ? "Select the whole Y series to delete it." :
      width()-b.columns < minimum ? ({xy:"Keep one Y series.",contingency:"Keep two count columns.",
        grouped:"Keep one replicate column."}[grid.layout] || "Keep one column.") : "";
    return {left:!locked && b.column > fixed && !full, right:!locked && end >= fixed && !full,
      reason, hint:reason || (full ? "Insertion would exceed 50 columns." : "")};
  }
  function actions() {
    const disabled = !grid?.ready || !anchor || !!editor || !!pending;
    const columns = !!columnOrigin, limits = columns && !disabled && columnLimits(bounds());
    for (const button of document.querySelectorAll(".grid-actions button")) {
      const id = button.id;
      if (["grid_delete_columns","grid_insert_left","grid_insert_right"].includes(id)) button.hidden = !columns;
      if (["grid_delete_rows","grid_insert_above","grid_insert_below"].includes(id)) button.hidden = columns;
      button.disabled = disabled || button.hidden || (id === "grid_delete_rows" && !wholeRows) ||
        (id === "grid_insert_left" && !limits.left) || (id === "grid_insert_right" && !limits.right) ||
        (id === "grid_delete_columns" && !!limits.reason);
    }
  }
  function describe(b) {
    if (!b) return "Select cells, row numbers or column headers";
    const rows = b.rows > 1 ? "Rows " + b.row + "–" + (b.row+b.rows-1) : "Row " + b.row;
    const cols = b.columns > 1 ? "Columns " + b.column + "–" + (b.column+b.columns-1) : "Column " + b.column;
    const hint = columnOrigin && columnLimits(b).hint;
    return (wholeRows ? rows + " selected" : columnOrigin ? cols + " selected" : rows + " · " + cols) +
      (b.rows*b.columns > 1 ? " · " + (b.rows*b.columns) + " cells" : "") + (hint ? " · " + hint : "");
  }
  // Only touch the edges that changed as a long selection grows or shrinks.
  function paintDifference(from, exclude, add) {
    if (!from) return;
    const rows = body().rows;
    for (let r=from.row; r<from.row+from.rows; r++) {
      const tr = rows[r-1];
      if (!tr) break;
      const overlap = exclude && r >= exclude.row && r < exclude.row + exclude.rows;
      if (from.whole && !(overlap && exclude.whole)) {
        tr.classList.toggle("grid-row-selected",add);
        tr.cells[0].querySelector(".grid-row")?.setAttribute("aria-pressed",String(add));
      }
      for (let c=from.column; c<from.column+from.columns; c++) {
        if (overlap && c >= exclude.column && c < exclude.column+exclude.columns) {
          c = exclude.column + exclude.columns - 1;
          continue;
        }
        const cell = tr.cells[c-1];
        if (!cell) break;
        cell.classList.toggle("grid-selected",add);
        if (from.paste) cell.classList.toggle("grid-pasted",add);
      }
    }
  }
  function paint(message, paste = false) {
    const cell = cellAt(anchor), b = bounds();
    // A settings update can redraw the same worksheet after the paste result.
    // Keep its highlight and message across those redraws until selection changes.
    lastPaste = paste ? {token:grid.token,message} : null;
    const next = b && {...b,whole:wholeRows,paste};
    const reuse = painted?.paste === next?.paste;
    paintDifference(painted, reuse && next, false);
    paintDifference(next, reuse && painted, true);
    if (columnOrigin || painted?.columnsSelected) {
      for (const button of grid.table.table().container().querySelectorAll(".dataTables_scrollHead .grid-column")) {
        const th = button.closest("th"), col = Number(button.dataset.gridColumn);
        const selected = !!columnOrigin && col >= b.column && col + th.colSpan <= b.column + b.columns;
        th.classList.toggle("grid-column-selected",selected);
        button.setAttribute("aria-pressed",String(selected));
      }
      if (next) next.columnsSelected = !!columnOrigin;
    }
    painted = next;
    if (activeCell !== cell) {
      if (activeCell) { activeCell.classList.remove("grid-anchor"); activeCell.tabIndex = -1; }
      activeCell = cell;
      if (cell) { cell.classList.add("grid-anchor"); cell.tabIndex = 0; }
    }
    actions();
    status(message || describe(b));
  }
  function focusSelection(reveal = true) {
    const cell = cellAt(anchor);
    if (!cell || editor) return;
    armed = true;
    cell.focus({preventScroll:true});
    if (reveal) revealGridCell(cellAt(tip));
  }
  function select(start, end = start, rows = false, reveal = true, origin = null) {
    if (!grid?.ready || !cellAt(start) || !cellAt(end)) return;
    // Keep navigation in the same order as queued typing. Moving the live
    // anchor now would replay a measurement into a different cell.
    if (pending?.keys.length) {
      const move = {selection:[start,end,rows,reveal,origin]};
      if (pending.keys.at(-1).selection) pending.keys.pop();
      pending.keys.push(move);
      return;
    }
    if (editor) editor.finish();
    anchor = start;
    tip = end;
    wholeRows = rows;
    columnOrigin = origin;
    selectionRevision++;
    paint();
    focusSelection(reveal);
  }
  function selectAll() {
    if (!canPaste() || editor) return false;
    select({row:1,column:1},{row:height(),column:width()},true,false);
    return true;
  }
  function revealGridCell(cell) {
    if (!grid || !cell?.isConnected) return;
    const scroller = cell.closest(".dataTables_scrollBody");
    if (!scroller?.clientHeight) return;
    const box = scroller.getBoundingClientRect(), target = cell.getBoundingClientRect();
    // Include the actual scroll area (excluding scrollbars). A fractional offset
    // can leave a sliver of the active row underneath the horizontal scrollbar.
    if (!columnOrigin && target.bottom > box.top + scroller.clientHeight)
      scroller.scrollTop += Math.ceil(target.bottom - box.top - scroller.clientHeight);
    if (!columnOrigin && target.top < box.top) scroller.scrollTop -= Math.ceil(box.top - target.top);
    if (target.right > box.left + scroller.clientWidth)
      scroller.scrollLeft += Math.ceil(target.right - box.left - scroller.clientWidth);
    if (target.left < box.left) scroller.scrollLeft -= Math.ceil(box.left - target.left);
    positions.set(grid.sheet, {top: scroller.scrollTop, left: scroller.scrollLeft});
    // The sheet itself can extend below the workspace on short displays.
    const content = scroller.closest(".content");
    if (columnOrigin || !content || !document.querySelector("#nav_data.active")) return;
    const frame = content.getBoundingClientRect(), current = cell.getBoundingClientRect();
    if (current.bottom > frame.bottom) content.scrollTop += Math.ceil(current.bottom - frame.bottom) + 10;
    else if (current.top < frame.top) content.scrollTop -= Math.ceil(frame.top - current.top) + 10;
  }

  function tsvField(value) {
    return /["\t\r\n]/.test(value) ? '"' + value.replace(/"/g,'""') + '"' : value;
  }
  function copyText(headings = false) {
    if (!canPaste() || editor) return null;
    if (pending) {status("Wait for the edit to finish before copying."); return null;}
    const b = bounds(), rows = body().rows, lines = [];
    if (headings) lines.push(grid.headers.slice(b.column-1,b.column-1+b.columns).map(tsvField).join("\t"));
    for (let r=b.row-1; r<b.row-1+b.rows; r++) {
      const fields = [], cells = rows[r].cells;
      // R supplies escaped strings. The DOM recovers the original text, with
      // neither HTML entities nor the CSS-only row numbers in the clipboard.
      for (let c=b.column-1; c<b.column-1+b.columns; c++) fields.push(tsvField(cells[c].textContent));
      lines.push(fields.join("\t"));
    }
    // Terminate even an empty last row so a single blank column round-trips.
    return lines.join("\r\n") + "\r\n";
  }
  function copyResult(ok) {
    if (!anchor) return;
    status(ok ? "Copied · " + describe(bounds()) : "Copy failed. Select the cells and try again.");
  }
  function copySelection(headings) {
    focusSelection(false);
    const text = copyText(headings);
    if (text === null) return;
    const host = window.webkit?.messageHandlers?.rdatacraft;
    if (host) return host.postMessage({type:"copy-cells",text});
    // Use the original click gesture for portable browsers without Clipboard API access.
    if (navigator.clipboard?.writeText) {
      navigator.clipboard.writeText(text).then(() => copyResult(true), () => copyResult(false));
    } else {
      const field = document.createElement("textarea");
      field.className = "grid-clipboard-target";
      field.value = text;
      document.body.appendChild(field);
      field.select();
      try { copyResult(document.execCommand("copy")); }
      finally { field.remove(); focusSelection(false); }
    }
  }

  function sendEdit(action, range, extra = {}) {
    if (pending) {status("Finishing the previous edit…"); return;}
    const scroller = grid.scroller;
    positions.set(grid.sheet,{top:scroller.scrollTop,left:scroller.scrollLeft});
    pending = {action, revision:selectionRevision, typed:!!extra.typed, keys:[]};
    setDraftDirty(true);
    actions();
    status(action === "paste" ? "Pasting cells…" : "Updating table…");
    input(action === "paste" ? "grid_paste" : "grid_edit",
      {sheet:grid.sheet, generation:grid.generation, token:grid.token, action, ...range, ...extra});
  }
  function pasteGrid(text) {
    if (!canPaste()) return false;
    if (editor && !/[\t\r\n]/.test(text)) {
      const field = editor.field;
      field.setRangeText(text,field.selectionStart,field.selectionEnd,"end");
      field.dispatchEvent(new Event("input",{bubbles:true}));
      return true;
    }
    if (editor) editor.finish(true);
    const b = bounds();
    focusSelection(false);
    sendEdit("paste",{row:b.row,column:b.column},{text,headers:$id("grid_paste_headers").value});
    return true;
  }
  function cancelDownload() {
    if (!saveRequested) return;
    saveRequested = null;
    window.webkit?.messageHandlers?.rdatacraft.postMessage({type:"grid-save-cancelled"});
  }
  function afterEdit(ok) {
    if (!ok) cancelDownload();
    if (pending) return;
    if (saveRequested && editor) editor.finish();
    if (pending) return;
    if (!editor) setDraftDirty(false);
    if (saveRequested) {
      const button = saveRequested;
      saveRequested = null;
      button.click();
    }
  }
  // Either Shiny's confirmation or the new table can arrive first. Highlight
  // only on the matching revision and never steal a later selection.
  function applyResult() {
    const result = pending?.result;
    if (!result || !grid.ready || result.token !== grid.token) return;
    const request = pending;
    pending = null;
    const start = {row:result.row, column:result.column};
    const end = {row:start.row+result.rows-1, column:start.column+result.columns-1};
    if (!request.typed && request.revision === selectionRevision && cellAt(start) && cellAt(end)) {
      anchor = start;
      tip = end;
      wholeRows = ["delete_rows","insert_above","insert_below"].includes(result.action);
      // After deleting, leave a single cell active. A second click must not
      // silently delete the next column that moved into the same position.
      columnOrigin = null;
      if (result.action === "delete_columns") tip = anchor;
      if (result.action === "insert_left" || result.action === "insert_right") {
        columnOrigin = {first:start.column,last:end.column};
        tip = {...end,row:1};
      }
      paint(result.message,!result.action);
    } else {
      actions();
      status(describe(bounds()));
    }
    if (armed && gridIsOpen()) {
      focusSelection(false);
      revealGridCell(cellAt(anchor));
    }
    // A fast typist may have entered the next measurement during the previous
    // redraw. Only replay it onto the same worksheet after validation.
    if (request.keys.length) {
      if ((!armed && !saveRequested) || !gridIsOpen() || !same(request.keyAnchor,anchor) || !cellAt(anchor)) {
        status("Selection changed. Check the last entry before saving.");
        afterEdit(false);
        return;
      }
      focusSelection(false);
      replayKeys(request.keys);
    }
    afterEdit(true);
  }
  function receiveResult(result) {
    if (!pending || pending.action !== (result.action || "paste") ||
        result.sheet !== grid.sheet || result.generation !== grid.generation) return;
    if (!result.ok) {
      pending = null;
      actions();
      status(result.message);
      afterEdit(false);
      return;
    }
    if (pending.action === "paste" && !pending.typed) $id("grid_paste_headers").value = "auto";
    pending.result = result;
    applyResult();
  }

  // Use the same checked block writer for typed values and pasted values.
  // Keep ordinary text editing local until Enter, Tab or blur. Escape cancels.
  function editCell(cell, initial) {
    if (editor || pending || !cell || cell.querySelector("input")) return;
    const point = at(cell);
    select(point);
    const original = cell.textContent;
    const field = document.createElement(original.includes("\n") ? "textarea" : "input");
    if (field.tagName === "INPUT") field.type = "text";
    field.className = "grid-editor";
    field.value = initial ?? original;
    field.setAttribute("aria-label",describe(bounds()));
    function finish(cancel = false) {
      if (editor?.field !== field) return;
      editor = null;
      const changed = !cancel && field.value !== original;
      field.replaceWith(document.createTextNode(original));
      actions();
      if (changed) sendEdit("paste",point,{text:tsvField(field.value),headers:"data",typed:true});
      else setDraftDirty(false);
    }
    editor = {field,finish};
    field.addEventListener("input",() => setDraftDirty(field.value !== original));
    setDraftDirty(field.value !== original);
    actions();
    field.addEventListener("blur",() => finish());
    field.addEventListener("keydown",e => {
      if (e.isComposing || !["Escape","Enter","Tab"].includes(e.key)) return;
      e.preventDefault();
      e.stopPropagation();
      finish(e.key === "Escape");
      const next = {...point};
      if (e.key !== "Escape") next[e.key === "Enter" ? "row" : "column"] += e.shiftKey ? -1 : 1;
      select(cellAt(next) ? next : point);
    });
    for (const node of Array.from(cell.childNodes)) if (node.nodeType === 3) node.remove();
    cell.appendChild(field);
    field.focus({preventScroll:true});
    if (initial === undefined) field.select();
  }

  function headerAt(target) {
    if (target?.closest(".grid-all,.column-edit-mark,input")) return null;
    const th = target?.closest("#data_grid .dataTables_scrollHead th");
    const first = Number(th?.querySelector(".grid-column")?.dataset.gridColumn);
    return first ? {first,last:first+th.colSpan-1} : null;
  }
  function selectColumns(range, extend = false, reveal = false) {
    const origin = extend && anchor ? (columnOrigin || {first:anchor.column,last:anchor.column}) : range;
    const reverse = range.first < origin.first;
    const start = {row:1,column:reverse ? origin.last : origin.first};
    const end = {row:1,column:reverse ? range.first : Math.max(range.last,origin.last)};
    if (extend && columnOrigin && same(start,anchor) && same(end,tip)) return;
    select(start,end,false,reveal,origin);
  }
  function stopDrag() {
    if (drag?.frame) cancelAnimationFrame(drag.frame);
    drag = null;
  }
  function extendDrag(cell) {
    if (!drag || !cell || !body().contains(cell)) return;
    const point = at(cell);
    if (wholeRows) point.column = 1;
    if (same(point,tip)) return;
    tip = point;
    selectionRevision++;
    paint();
  }
  function dragScroll() {
    if (!drag) return;
    drag.frame = null;
    const scroller = grid.scroller, box = scroller.getBoundingClientRect();
    const frame = scroller.closest(".content").getBoundingClientRect();
    const x1 = Math.max(box.left,frame.left)+1, x2 = Math.min(box.left+scroller.clientWidth,frame.right)-1;
    const y1 = Math.max(box.top,frame.top)+1, y2 = Math.min(box.top+scroller.clientHeight,frame.bottom)-1;
    const step = (x,a,b) => x < a ? -Math.min(a-x+3,28) : x > b ? Math.min(x-b+3,28) : 0;
    const dx = wholeRows ? 0 : step(drag.x,x1,x2), dy = drag.columns ? 0 : step(drag.y,y1,y2);
    const before = [scroller.scrollTop,scroller.scrollLeft];
    if (dy) scroller.scrollTop += dy;
    if (dx) scroller.scrollLeft += dx;
    const x = Math.max(x1,Math.min(x2,drag.x));
    const hit = document.elementFromPoint(x,drag.columns ? drag.headerY : Math.max(y1,Math.min(y2,drag.y)));
    if (drag.columns) {
      const range = headerAt(hit?.closest("th"));
      if (range) selectColumns(range,true);
    } else extendDrag(hit?.closest("#data_grid tbody td"));
    if (before[0] !== scroller.scrollTop || before[1] !== scroller.scrollLeft)
      drag.frame = requestAnimationFrame(dragScroll);
  }
  function choose(e,cell) {
    const point = at(cell);
    const rows = !!e.target.closest(".grid-row");
    const start = e.shiftKey && anchor ? {...anchor} : point;
    if (rows) start.column = 1;
    select(start, point, rows);
  }
  function queueKey(entry) {
    if (!pending.keys.length) pending.keyAnchor = {...anchor};
    pending.keys.push(entry);
  }
  function replayKeys(keys) {
    for (const entry of keys) {
      if (pending) {queueKey(entry); continue;}
      if (entry.selection) {select(...entry.selection); continue;}
      const {key,shiftKey} = entry;
      const field = editor?.field;
      if (field && key.length === 1) {
        field.setRangeText(key,field.selectionStart,field.selectionEnd,"end");
        field.dispatchEvent(new Event("input",{bubbles:true}));
      } else {
        (field || cellAt(anchor))?.dispatchEvent(new KeyboardEvent("keydown",{key,shiftKey,bubbles:true,cancelable:true}));
      }
    }
  }
  function move(e) {
    if (e.defaultPrevented || e.isComposing) return;
    if (pending?.typed && armed && gridIsOpen() && !e.altKey && !e.ctrlKey && !e.metaKey &&
        (e.target === document.body || e.target.matches("#data_grid td")) &&
        (e.key.length === 1 || ["Enter","Tab","Backspace","Escape"].includes(e.key))) {
      e.preventDefault();
      if (e.key === "Backspace") {
        if (pending.keys.at(-1)?.key.length === 1) pending.keys.pop();
      } else if (e.key === "Escape") pending.keys = [];
      else queueKey({key:e.key,shiftKey:e.shiftKey});
      return;
    }
    if (!e.target.matches("#data_grid td") || !canPaste()) return;
    const mod = e.metaKey || e.ctrlKey, key = e.key.toLowerCase();
    if (mod && !e.altKey && !e.shiftKey && key === "c") {
      e.preventDefault(); copySelection(false); return;
    }
    if (mod && key === "a") {e.preventDefault(); selectAll(); return;}
    if (mod && e.key === " ") {
      e.preventDefault(); selectColumns({first:anchor.column,last:anchor.column}); return;
    }
    if (mod || e.altKey) return;
    if (e.key === "Delete" || e.key === "Backspace") {
      e.preventDefault();
      if (!e.repeat) sendEdit("clear",bounds());
      return;
    }
    if (e.shiftKey && e.key === " ") {
      e.preventDefault(); select({row:anchor.row,column:1},{row:tip.row,column:1},true); return;
    }
    if (e.key === "Escape") {e.preventDefault(); select(anchor); return;}
    const step = e.shiftKey ? -1 : 1;
    const delta = {ArrowDown:[1,0],ArrowUp:[-1,0],ArrowLeft:[0,-1],ArrowRight:[0,1],
                   Tab:[0,step],Enter:[step,0]}[e.key];
    if (delta) {
      const extend = e.shiftKey && key.startsWith("arrow"), start = extend ? tip : anchor;
      const next = {row:start.row+delta[0],column:start.column+delta[1]};
      if (!cellAt(next)) { if (key !== "tab") e.preventDefault(); return; }
      e.preventDefault();
      if (extend && columnOrigin && delta[1]) selectColumns({first:next.column,last:next.column},true,true);
      else select(extend ? anchor : next, next, extend && wholeRows && !delta[1]);
    } else if (e.key === "F2" || e.key.length === 1) {
      e.preventDefault();
      editCell(cellAt(anchor),e.key === "F2" ? undefined : e.key);
    }
  }

  function bind(table, identity) {
    grid?.disconnect?.();
    if (identity.generation !== grid?.generation) positions.clear();
    if (identity.generation !== grid?.generation || identity.sheet !== grid?.sheet) {
      if (pending) { cancelDownload(); setDraftDirty(false); }
      anchor = tip = pending = lastPaste = null;
      columnOrigin = null;
      wholeRows = armed = false;
      $id("grid_paste_headers").value = "auto";
    } else if (grid.token !== identity.token) {
      if (pending?.result && pending.result.token !== identity.token) {
        pending = null;
        afterEdit(false);
      }
      lastPaste = null;
      tip = anchor;
      columnOrigin = null;
      wholeRows = false;
    }
    const scroller = table.table().container().querySelector(".dataTables_scrollBody");
    grid = {table,...identity,scroller};
    if (!anchor) status(describe(null));
    actions();
    if (!scroller) return;
    let frame = null, drawing = false;
    const isCurrent = () => grid.table === table && scroller.isConnected;
    const remember = () => {
      if (isCurrent() && !drawing && !grid.replacing && scroller.clientHeight)
        positions.set(grid.sheet,{top:scroller.scrollTop,left:scroller.scrollLeft});
    };
    // DataTables renders the scrolling header in a separate table. Match its
    // physical columns to the body, including the row-number gutter and XY spans.
    const headerTable = table.table().container().querySelector(".dataTables_scrollHead table");
    function alignColumns() {
      if (!headerTable || !grid.ready || !scroller.clientWidth) return;
      const widths = Array.from(body().rows[0].cells, cell => cell.getBoundingClientRect().width);
      const total = widths.reduce((sum,w) => sum+w,0);
      if (!total) return;
      let cols = headerTable.querySelector("colgroup");
      if (!cols) {
        cols = document.createElement("colgroup");
        headerTable.prepend(cols);
      }
      if (cols.children.length !== widths.length)
        cols.replaceChildren(...widths.map(() => document.createElement("col")));
      widths.forEach((w,i) => {cols.children[i].style.width = w + "px";});
      headerTable.style.tableLayout = "fixed";
      headerTable.style.width = total + "px";
      headerTable.parentNode.style.width = total + "px";
      headerTable.parentNode.style.paddingRight = (scroller.offsetWidth-scroller.clientWidth) + "px";
    }
    function restore() {
      if (!isCurrent() || !grid.ready) return;
      if (!scroller.clientHeight) {applyResult(); return;}
      alignColumns();
      const position = positions.get(grid.sheet);
      if (position) {
        scroller.scrollTop = position.top;
        scroller.scrollLeft = position.left;
      }
      if (anchor && !cellAt(anchor)) {
        anchor = tip = null;
        columnOrigin = null;
        wholeRows = false;
        status(describe(null));
      }
      if (!anchor && grid.blank && !pending) {
        anchor = tip = {row:1,column:1};
        armed = true;
      }
      applyResult();
      if (!anchor) { actions(); return; }
      if (!activeCell || activeCell !== cellAt(anchor)) paint(lastPaste?.message,lastPaste?.token === grid.token);
      if (armed && document.activeElement === document.body && gridIsOpen()) focusSelection(false);
      if (!drag && !editor && !pending) revealGridCell(cellAt(anchor));
    }
    function draw() {
      if (!isCurrent()) return;
      drawing = true;
      grid.ready = !!table.rows().count() && !!height() && !body().querySelector(".dataTables_empty");
      if (!grid.ready) return;
      painted = activeCell = null;
      const header = table.table().container().querySelector(".dataTables_scrollHead th");
      if (header && !header.querySelector(".grid-all")) {
        const all = document.createElement("button");
        all.type = "button";
        all.className = "grid-all";
        all.title = "Select all cells";
        all.setAttribute("aria-label",all.title);
        header.prepend(all);
      }
      for (const tr of body().rows) {
        const cell = tr.cells[0];
        if (!cell.querySelector(".grid-row")) {
          const button = document.createElement("button");
          button.type = "button";
          button.tabIndex = -1;
          button.className = "grid-row";
          button.dataset.number = tr.sectionRowIndex + 1;
          button.setAttribute("aria-label","Select row " + button.dataset.number);
          button.setAttribute("aria-pressed","false");
          button.title = "Select row " + button.dataset.number + ". Drag or Shift-click for more rows.";
          cell.prepend(button);
        }
        for (const td of tr.cells) td.tabIndex = -1;
      }
      // WebKit may pause animation frames while a desktop window is in the background.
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
    sizing.observe(body());
    grid.disconnect = () => {
      stopDrag();
      editor?.finish(true);
      painted = activeCell = null;
      sizing.disconnect();
      if (frame !== null) cancelAnimationFrame(frame);
      scroller.removeEventListener("scroll",remember);
      table.off("draw.dt.rdatacraft",draw);
      table.off("column-sizing.dt.rdatacraft",alignColumns);
    };
    scroller.addEventListener("scroll",remember);
    table.on("draw.dt.rdatacraft", draw);
    table.on("column-sizing.dt.rdatacraft",alignColumns);
    draw();
  }

  window.RDataCraftGrid = {
    bind, canPaste, copyText, copyResult, selectAll, pasteNative:pasteGrid,
    renameHeader(button) {
      if(!grid || button.querySelector("input")) return;
      const heading = button.closest(".column-heading");
      if (!heading || heading.querySelector("input")) return;
      const source={sheet:grid.sheet,token:grid.token}, original=heading.querySelector(".grid-column").textContent;
      const savedNodes=Array.from(heading.childNodes);
      const field=document.createElement("input");field.type="text";field.value=original;field.maxLength=100;field.className="column-name-editor";
      field.setAttribute("aria-label","Column name");let done=false,cancel=false;
      function finish(){if(done)return;done=true;heading.replaceChildren(...savedNodes);
        if(!cancel && field.value.trim()!==original) {input("rename_column",{...source,column:Number(button.dataset.renameColumn),name:field.value});status("Renaming column…");}}
      field.addEventListener("click",e=>e.stopPropagation());
      field.addEventListener("keydown",e=>{e.stopPropagation();if(e.key==="Enter" || e.key==="Escape"){e.preventDefault();cancel=e.key==="Escape";finish();}});
      field.addEventListener("blur",finish);heading.replaceChildren(field);field.focus();field.select();
    },
    noText() {
      if (document.activeElement === clipboardTarget) focusSelection(false);
      status("Copy cells or text before pasting.");
    }
  };

  $(function () {
    $(document).on("shiny:recalculating", "#data_grid", () => { if (grid) grid.replacing = true; });
    Shiny.addCustomMessageHandler("rdatacraft-paste-result",receiveResult);
    Shiny.addCustomMessageHandler("rdatacraft-grid-edit-result",receiveResult);
    // Let Save / Save As finish any active cell before downloading the study.
    document.addEventListener("click",e => {
      const download = e.target.closest("#save_project,#save_project_copy,#export_data");
      if (!download) return;
      editor?.finish();
      if (!pending) return;
      e.preventDefault();
      e.stopImmediatePropagation();
      saveRequested = download;
    }, true);
    document.addEventListener("mousedown", e => {
      if (e.button !== 0 || e.target.matches("input,textarea")) return;
      const range = headerAt(e.target);
      const queued = pending?.keys.length;
      if (range && grid?.ready) {
        e.preventDefault();
        selectColumns(range,e.shiftKey);
        if (!queued) drag = {columns:true,headerY:e.clientY};
        return;
      }
      const cell = e.target.closest("#data_grid tbody td");
      if (!cell || !grid?.ready || !body().contains(cell)) return;
      e.preventDefault();
      choose(e,cell);
      if (!queued) drag = {};
    });
    document.addEventListener("mousemove", e => {
      if (!drag) return;
      if (!(e.buttons & 1)) {stopDrag(); return;}
      drag.x = e.clientX;
      drag.y = e.clientY;
      const range = drag.columns && headerAt(e.target.closest("th"));
      if (range) selectColumns(range,true);
      else if (!drag.columns) extendDrag(e.target.closest("#data_grid tbody td"));
      if (!drag.frame) drag.frame = requestAnimationFrame(dragScroll);
    });
    window.addEventListener("mouseup",stopDrag);
    window.addEventListener("blur",stopDrag);
    document.addEventListener("click",e => {
      if (e.target.closest("#data_grid .grid-all") && grid?.ready) {
        select({row:1,column:1},{row:height(),column:width()},true,false);
        return;
      }
      const range = headerAt(e.target);
      if (range && !e.detail && grid?.ready) {selectColumns(range,e.shiftKey); return;}
      // Mouse selections already started at mousedown. A click from a keyboard
      // or another accessibility input has no preceding mousedown.
      const cell = e.target.closest("#data_grid tbody td");
      if (cell && !e.detail && !e.target.matches("input,textarea")) choose(e,cell);
    });
    document.addEventListener("dblclick",e => {
      if (e.target.matches("#data_grid tbody td")) editCell(e.target);
    });
    $id("grid_paste_headers").addEventListener("change", () => focusSelection(false));
    document.querySelector(".grid-actions").addEventListener("click",e => {
      const button = e.target.closest("button");
      if (!button || !anchor || button.disabled || !gridIsOpen()) return;
      if (button.id.startsWith("grid_copy")) return copySelection(button.id === "grid_copy_headers");
      focusSelection(false);
      sendEdit(button.id.slice(5),bounds());
    });
    document.addEventListener("focusin",e => {
      if (e.target === clipboardTarget) return;
      const cell = e.target.closest("#data_grid tbody td");
      armed = !!cell;
      if (cell && !editor && !same(at(cell),anchor)) select(at(cell));
    });
    document.addEventListener("copy",e => {
      if (!e.clipboardData) return;
      const text = copyText();
      if (text === null) return;
      e.preventDefault();
      e.clipboardData.setData("text/plain",text);
      copyResult(true);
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
        const target = document.createElement("textarea"), cell = cellAt(anchor);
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
      move(event);
    });
  });
})();
