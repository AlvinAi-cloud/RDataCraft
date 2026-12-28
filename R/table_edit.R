# Preserve analysis and appearance references when headers change in place.
pc_rename_header_settings <- function(s, before, after) {
  if (ncol(before)!=ncol(after) || identical(names(before),names(after)) || setequal(names(before),names(after))) return(s)
  if (s$layout == "multiple") return(pc_pca_rename_settings(s,names(before),names(after)))
  if (!s$layout %in% c("column","xy")) return(s)
  old <- pc_table_series(before,s$layout); new <- pc_table_series(after,s$layout)
  if (length(old)!=length(new)) return(s)
  rename <- function(values) {i<-match(values,old);keep<-!is.na(i);values[keep]<-new[i[keep]];values}
  for(key in c("group1","group2","xy_compare_group1","xy_compare_group2")) s[[key]]<-rename(s[[key]])
  s<-pc_rename_fit_groups(s,old,new)
  styles <- pc_series_styles(s$series_styles)
  if (length(styles)) {
    # Retired style keys must not collide with a newly named, active series.
    styles <- styles[intersect(old,names(styles))]
    names(styles)<-rename(names(styles))
    s$series_styles<-if(length(styles)) as.character(jsonlite::toJSON(styles,auto_unbox=TRUE)) else "{}"
  }
  s
}

# Structural edits are validated as a complete candidate and committed once.
pc_edit_rows <- function(tab, layout, action, first, count = 1L) {
  whole <- function(x) is.numeric(x) && length(x) == 1L && is.finite(x) && x == floor(x) && x >= 1
  if (!whole(first) || !whole(count) || !action %in% c("insert", "delete")) stop("Choose a valid row and positive whole row count.", call. = FALSE)
  if (action == "delete") {
    if (first + count - 1L > nrow(tab) || count >= nrow(tab)) stop("Keep at least one row; choose a range inside the table.", call. = FALSE)
    tab <- tab[-seq.int(first, length.out = count), , drop = FALSE]
  } else {
    if (first > nrow(tab) + 1L || nrow(tab) + count > 10000) stop("Insert within the table or after its last row, up to 10,000 rows.", call. = FALSE)
    added <- tab[rep(1L, count), , drop = FALSE]; added[,] <- NA_character_
    if (layout == "contingency") {
      added[, -1] <- "0"
      labels <- tab[[1]]
      for (i in seq_len(count)) {label <- paste("Category",length(labels)+1);while(label %in% labels) label <- paste0(label," new");added[i,1] <- label;labels <- c(labels,label)}
    }
    tail_rows <- if (first <= nrow(tab)) seq.int(first,nrow(tab)) else integer()
    tab <- rbind(tab[seq_len(first - 1L), , drop = FALSE], added, tab[tail_rows, , drop = FALSE])
  }
  rownames(tab) <- NULL
  pc_normalize(tab, layout, allow_empty = TRUE, allow_incomplete = layout == "survival")
  tab
}

# All counts are physical grid columns, including protected fields and Y
# replicates. A transient layout mismatch during redraw disables column edits.
pc_grid_column_rules <- function(tab, layout) {
  width <- if (is.data.frame(tab)) ncol(tab) else 0L
  locked <- list(fixed = width, unit = 1L, minimum = width)
  if (!width || !nrow(tab) || !is.character(layout) || length(layout) != 1L ||
      is.na(layout) || anyNA(names(tab)) || any(!nzchar(trimws(names(tab)))) ||
      anyDuplicated(names(tab))) return(locked)
  rules <- switch(layout,
    column = , multiple = list(fixed = 0L, unit = 1L, minimum = 1L),
    grouped = list(fixed = 2L, unit = 1L, minimum = 3L),
    contingency = list(fixed = 1L, unit = 1L, minimum = 3L),
    xy = {
      unit <- tryCatch(pc_xy_structure(tab)$n, error = function(e) NULL)
      if (is.null(unit)) return(locked)
      list(fixed = 1L, unit = unit, minimum = 1L + unit)
    },
    locked)
  if (width < rules$minimum) locked else rules
}

# Reserve all subcolumn names before assigning any values. A retained heading
# can already contain the next number, e.g. after removing a middle series.
pc_insert_grid_columns <- function(tab, layout, column, columns, unit, reserved = character()) {
  width <- ncol(tab)
  if (width + columns > 50L) stop("This insertion would exceed 50 columns.", call. = FALSE)
  xy <- layout == "xy"
  prefix <- if (xy) "Series" else "Column"
  number <- if (xy) (width - 1L) %/% unit else width
  suffix <- if (xy && endsWith(names(tab)[2L], " [rep 1]")) paste0(" [rep ", seq_len(unit), "]") else ""
  unavailable <- c(names(tab), reserved)
  if (xy) unavailable <- c(unavailable, sub(" \\[rep [0-9]+\\]$", "", unavailable))
  value <- if (layout == "contingency") "0" else NA_character_
  for (i in seq_len(columns %/% unit)) {
    repeat {
      number <- number + 1L
      name <- paste(prefix, number)
      headers <- paste0(name, suffix)
      if (!any(c(name, headers) %in% unavailable)) break
    }
    for (header in headers) tab[[header]] <- value
  }
  tab[append(seq_len(width), width + seq_len(columns), after = column - 1L)]
}

# The range must be fully inside the displayed table. Unlike pasting, clearing
# cells must never extend the table or shift the observations in a single column.
pc_grid_edit <- function(tab, layout, action, row, column, rows, columns, reserved = character()) {
  column_actions <- c("insert_left", "insert_right", "delete_columns")
  if (!is.character(action) || length(action) != 1L ||
      !action %in% c("clear", "delete_rows", "insert_above", "insert_below", column_actions))
    stop("Choose a cell, row or column action.", call. = FALSE)
  valid <- function(x, limit) is.numeric(x) && length(x) == 1L && is.finite(x) &&
    x == floor(x) && x >= 1 && x <= limit
  if (!valid(row, nrow(tab)) || !valid(rows, nrow(tab)) ||
      !valid(column, ncol(tab)) || !valid(columns, ncol(tab)) ||
      row + rows - 1L > nrow(tab) || column + columns - 1L > ncol(tab))
    stop("Select a range inside the current table.", call. = FALSE)

  if (action == "clear") {
    tab <- pc_paste_block(tab, matrix(NA_character_, rows, columns), row, column, layout)
    count <- rows * columns
    label <- if (count == 1L) "clear cell" else "clear cells"
    message <- if (count == 1L) "Cleared 1 cell." else sprintf("Cleared %d cells.", count)
  } else if (action %in% column_actions) {
    rules <- pc_grid_column_rules(tab, layout)
    if (rules$fixed == ncol(tab)) stop("This table has a fixed column layout.", call. = FALSE)
    unit <- rules$unit
    deleting <- action == "delete_columns"
    if (deleting) {
      if (row != 1L || rows != nrow(tab))
        stop("Select whole columns using their headers before deleting.", call. = FALSE)
      if (column <= rules$fixed) stop("This selection includes a required column.", call. = FALSE)
      if ((column - rules$fixed - 1L) %% unit != 0L || columns %% unit != 0L)
        stop("Select every replicate in each Y series before deleting.", call. = FALSE)
      if (ncol(tab) - columns < rules$minimum)
        stop(switch(layout, contingency = "Keep at least two count columns.",
          grouped = "Keep at least one replicate column.", xy = "Keep at least one Y series.",
          "Keep at least one column."), call. = FALSE)
      tab <- tab[-seq.int(column, length.out = columns)]
      column <- min(column, ncol(tab) - unit + 1L)
    } else {
      last <- column + columns - 1L
      right <- action == "insert_right"
      if ((right && last < rules$fixed) || (!right && column <= rules$fixed))
        stop("Insert after the required columns.", call. = FALSE)
      if (layout == "xy") {
        # Round both edges to whole Y series. X alone inserts one series.
        column <- 2L + (max(column, 2L) - 2L) %/% unit * unit
        last <- 1L + ceiling((last - 1L) / unit) * unit
        columns <- max(unit, last - column + 1L)
      }
      if (right) column <- last + 1L
      tab <- pc_insert_grid_columns(tab, layout, column, columns, unit, reserved)
    }
    pc_normalize(tab, layout, allow_empty = TRUE)
    count <- if (layout == "xy") sprintf("%d Y series", columns %/% unit) else
      if (columns == 1L) "1 column" else sprintf("%d columns", columns)
    label <- paste(if (deleting) "delete" else "insert", count)
    message <- paste0(if (deleting) "Deleted " else "Inserted ", count, ".")
    row <- 1L
    rows <- nrow(tab)
    if (deleting) columns <- unit
  } else {
    count <- if (rows == 1L) "1 row" else sprintf("%d rows", rows)
    if (action == "delete_rows") {
      if (column != 1L || columns != ncol(tab))
        stop("Select whole rows by clicking the row numbers before deleting.", call. = FALSE)
      tab <- pc_edit_rows(tab, layout, "delete", row, rows)
      row <- min(row, nrow(tab))
      rows <- 1L
      label <- paste("delete", count)
      message <- paste0("Deleted ", count, ".")
    } else {
      if (action == "insert_below") row <- row + rows
      tab <- pc_edit_rows(tab, layout, "insert", row, rows)
      label <- paste("insert", count)
      message <- paste0("Inserted ", count, ".")
    }
    column <- 1L
    columns <- ncol(tab)
  }
  list(table = tab, label = label, message = message, row = row, column = column, rows = rows, columns = columns)
}

pc_table_series <- function(tab, layout) {
  if (layout == "xy") return(pc_xy_structure(tab)$groups)
  if (layout == "column") return(names(tab))
  character()
}
pc_edit_series <- function(tab, layout, action, series, name = "") {
  groups <- pc_table_series(tab, layout)
  if (!length(groups) || !series %in% groups || !action %in% c("rename","delete","left","right")) stop("Choose a Column group or XY series.", call. = FALSE)
  columns <- if (layout == "xy") split(seq.int(2L,ncol(tab)),factor(pc_xy_structure(tab)$series,levels=groups)) else setNames(as.list(seq_len(ncol(tab))),groups)
  i <- match(series, groups)
  if (action == "rename") {
    name <- trimws(name)
    if (length(name) != 1L || is.na(name) || !nzchar(name) || nchar(name) > 100 || grepl("[[:cntrl:]]| \\[rep [0-9]+\\]$",name) || (name != series && name %in% groups)) stop("Enter a unique series name of 1–100 characters.", call. = FALSE)
    ids <- columns[[series]]
    marked <- layout == "xy" && endsWith(names(tab)[2L], " [rep 1]")
    names(tab)[ids] <- if (marked) paste0(name," [rep ",seq_along(ids),"]") else name
  } else if (action == "delete") {
    if (length(groups) == 1L) stop("Keep at least one data series.", call. = FALSE)
    tab <- tab[, -columns[[series]], drop = FALSE]
  } else {
    target <- i + if (action == "left") -1L else 1L
    if (target < 1L || target > length(groups)) stop("The series is already at that edge.", call. = FALSE)
    order <- seq_along(groups); order[c(i,target)] <- order[c(target,i)]
    tab <- tab[, c(if(layout == "xy") 1L,unlist(columns[order],use.names=FALSE)), drop = FALSE]
  }
  pc_normalize(tab, layout, allow_empty = TRUE)
  tab
}

# Header edits change labels only; XY shared headers rename a complete replicate block.
pc_rename_header <- function(tab, layout, column, name) {
  if (!is.numeric(column) || length(column)!=1L || !is.finite(column) || column!=floor(column) || column<1 || column>ncol(tab)) stop("Choose a current column header.",call.=FALSE)
  if (!is.character(name) || length(name)!=1L || is.na(name) || !nzchar(trimws(name)) || nchar(trimws(name))>100 || grepl("[[:cntrl:]]",name)) stop("Enter a unique column name of 1–100 characters, without line breaks.",call.=FALSE)
  name <- trimws(name)
  if(layout=="xy" && column>1) return(pc_edit_series(tab,layout,"rename",pc_xy_structure(tab)$series[column-1],name))
  names(tab)[column] <- name
  tab <- pc_check_table(tab)
  pc_normalize(tab,layout,allow_empty=TRUE,allow_incomplete=TRUE)
  tab
}
