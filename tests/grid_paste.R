app <- source("app.R")$value
checks <- 0L
check <- function(ok, label) {if (!isTRUE(ok)) stop("FAIL: ", label, call. = FALSE); checks <<- checks + 1L; cat("PASS:", label, "\n")}
errors <- function(expr) inherits(tryCatch(force(expr), error = identity), "error")
base <- pc_check_table(data.frame(A = 1:3, B = 4:6))
p <- pc_paste_cells(base, "10\t20\r\n30\t40\r\n", 2, 1, "column")
check(identical(unname(as.matrix(p[2:3, ])), matrix(c("10", "30", "20", "40"), 2)), "CRLF block fills the selected rectangle")
check(identical(p[1, ], base[1, ]) && identical(names(p), names(base)), "values paste preserves headers and cells outside the block")
p <- pc_paste_cells(base, "7\t8\t9\n10\t11\t12", 3, 2, "column")
check(nrow(p) == 4 && ncol(p) == 4 && p[4,4] == "12", "paste expands both dimensions")
check(is.na(p[4,1]) && is.na(p[1,4]), "expansion leaves unobserved numeric cells missing")
check(p[3,2] == "7", "first copied numeric row remains data")
p <- pc_paste_cells(base, "7\t\n\t0\n", 1, 1, "column")
check(is.na(p[1,2]) && is.na(p[2,1]) && p[2,2] == "0", "blank clipboard cells differ from observed zeros")
p <- pc_paste_cells(base, "\n", 2, 1, "column")
check(is.na(p[2,1]) && p[1,1] == "1", "empty single cell clears its target")
check(identical(as.vector(pc_clipboard_cells("1\n\n3\n")), c("1", NA_character_, "3")), "single-column blocks retain blank interior rows")
check(nrow(pc_clipboard_cells("\n\n")) == 2, "all-blank rows retain their copied extent")
block <- pc_clipboard_cells("\ufeffDose (µM)\tΔ signal\tTime\r\n-2.50E-7\t0\t\r\n\t\t\r\n+3.2\t-1.2e+03\t0007\r\n")
check(identical(dim(block), c(4L,3L)) && identical(block[1,],c("Dose (µM)","Δ signal","Time")), "Excel headers preserve Unicode and ignore a leading byte order mark")
check(all(is.na(block[3,])) && is.na(block[2,3]) && identical(block[4,],c("+3.2","-1.2e+03","0007")), "a blank row, a trailing blank cell and exact numeric spellings survive decoding")
p <- pc_paste_block(base, block, 2, 1, "column", TRUE)
check(identical(p[2,1],"-2.50E-7") && identical(p[2,2],"0") && identical(p[4,3],"0007") && all(is.na(p[3,])), "a decoded range can be applied at an offset without parsing again")
check(identical(pc_clipboard_cells('""\t"001"\r"-1.20"\t""\r'),matrix(c(NA,"-1.20","001",NA),2)), "bare CR separators and quoted blanks retain a rectangular shape")
check(identical(pc_clipboard_cells("1\r\n\r\n\r\n")[,1], c("1",NA_character_,NA_character_)), "trailing empty rows are kept once each")
p <- pc_paste_cells(base, "Vehicle\tDose\n7\t8\n9\t10", 1, 1, "column", TRUE)
check(identical(names(p), c("Vehicle", "Dose")) && p[1,1] == "7" && p[3,1] == "3", "explicit header mode renames destination columns without clearing other rows")
p <- pc_paste_cells(base, "Dose\tHigh\n7\t8", 2, 2, "column", TRUE)
check(identical(names(p), c("A", "Dose", "High")) && p[2,3] == "8", "header paste works at a column offset and adds columns")
check(errors(pc_paste_cells(base, "A\tA\n1\t2", 1, 1, "column", TRUE)), "duplicate copied headers are rejected")
check(errors(pc_paste_cells(base, "A\n1", 1, 2, "column", TRUE)), "copied headers cannot collide with untouched columns")
named <- base; names(named)[1] <- "Column 3"
p <- pc_paste_cells(named, "1\t2\t3\n4\t5\t6\n", 1, 1, "column")
check(identical(names(p)[1:2],names(named)) && ncol(p)==3 && !anyDuplicated(names(p)) && p[2,3]=="6", "new columns avoid names that already exist")
check(errors(pc_paste_cells(base, "Name", 1, 1, "column", TRUE)), "headers alone cannot silently erase data")
check(errors(pc_paste_cells(base, "1\t2\n3", 1, 1, "column")), "ragged clipboard blocks are rejected")
check(errors(pc_clipboard_cells('"unclosed')), "unterminated quoted clipboard text is rejected")
check(errors(pc_clipboard_cells('Dose\tY\n1\t"2"3\n')), "malformed quoted numeric values cannot silently concatenate to another number")
check(errors(pc_clipboard_cells('1\t2\r\n3\t"4\r\n')), "unterminated last field rejects the preceding valid rows too")
check(errors(pc_clipboard_cells('1\t2\r\n3\t4\r\n\r\n')), "a short trailing record cannot silently shift data")
check(errors(pc_paste_cells(base, "1\tbad", 1, 1, "column")), "mixed valid and invalid numeric cells reject the entire block")
check(errors(pc_paste_cells(base, "Inf", 1, 1, "column")), "nonfinite numbers are rejected")
check(errors(pc_paste_cells(base, "1", 1.5, 1, "column")) && errors(pc_paste_cells(base, "1", 0, 1, "column")), "invalid anchors cannot be rounded or shifted")
check(errors(pc_paste_cells(base, "1", 4, 1, "column")), "anchor must be an existing cell")
check(errors(pc_paste_cells(base, paste(rep("1", 51), collapse = "\t"), 1, 1, "column")), "paste respects the 50-column limit")
check(errors(pc_paste_cells(base, paste(rep("1", 10000), collapse = "\n"), 2, 1, "column")), "paste respects the 10000-row limit including its offset")
check(errors(pc_clipboard_cells(paste(rep("a", 5000001), collapse = ""))), "clipboard payload size is bounded")
xy <- pc_blank("xy")
p <- pc_paste_cells(xy, "0\t2\n1\t3", 1, 1, "xy")
check(pc_normalize(p, "xy")$rows == 6 && p[2,2] == "3", "XY block preserves matched X/Y observations")
check(errors(pc_paste_cells(xy, "9", 1, 2, "xy")), "Y without its X is rejected")
reps <- pc_xy_replicates(xy, 2)
names(reps)[1] <- "Series 3 [rep 1]"
p <- pc_paste_cells(reps, "0\t1\t2\t3\t4\t5\t6\t7\r\n1\t2\t3\t4\t5\t6\t7\t8\r\n",1,1,"xy")
check(ncol(p)==9 && pc_xy_structure(p)$n==2 && p[2,8]=="8" && all(is.na(p[[9]])), "generated XY names avoid collisions without separating replicate subcolumns")
p <- pc_paste_cells(reps, "Dose\tA [rep 1]\tA [rep 2]\tB [rep 1]\tB [rep 2]\tC [rep 1]\n0\t1\t2\t3\t4\t5",1,1,"xy",TRUE)
check(identical(pc_xy_structure(p)$groups,c("A","B","C")) && names(p)[7]=="C [rep 2]" && all(is.na(p[[7]])), "a header paste ending in a new partial XY series completes its empty replicate")
check(errors(pc_paste_cells(reps, "Dose\tA [rep 1]\tA [rep 2]\tB [rep 1]\tB [rep 2]\tC [rep 2]\n0\t1\t2\t3\t4\t5",1,1,"xy",TRUE)), "misnumbered pasted replicate names are rejected")
check(errors(pc_paste_cells(reps, paste(1:50,collapse="\t"),1,1,"xy")), "rounding a partial replicate series cannot exceed the column limit")
grouped <- pc_example("grouped")$table
p <- pc_paste_cells(grouped, '"Day\t1"\t"Drug, low"\t2\n"Day\n2"\t"Drug, high"\t3', 1, 1, "grouped")
check(p[1,1] == "Day\t1" && p[2,1] == "Day\n2" && p[1,2] == "Drug, low", "quoted tabs, newlines and comma labels are parsed as text cells")
p <- pc_paste_cells(grouped, '"Day ""1"""\t"Drug,\r\nhigh"\t-5.4E-2\r\nDay 2\tNA\t3\r\n', 1, 1, "grouped")
check(p[1,1]=='Day "1"' && p[1,2]=="Drug,\nhigh" && p[2,2]=="NA", "doubled quotes and CRLF inside a cell survive while the string NA remains a label")
counts <- pc_example("contingency")$table
p <- pc_paste_cells(counts, "New outcome\t3\t4\nOther\t0\t2", 2, 1, "contingency")
check(nrow(p) == 3 && pc_normalize(p, "contingency")$counts[3,2] == 2, "count-table paste adds labeled categories")
p <- pc_paste_cells(counts, "6\t7\t8", 1, 2, "contingency")
check(ncol(p) == 4 && p[2,4] == "0", "new count columns initialize uncovered cells to zero")
check(errors(pc_paste_cells(counts, "-1", 1, 2, "contingency")), "negative counts are rejected")
check(errors(pc_paste_cells(counts, "", 1, 2, "contingency")), "blank count cells cannot be mistaken for zeros")
survival <- pc_blank("survival")
p <- pc_paste_cells(survival, "2\t1\tA\n4\t0\tB", 1, 1, "survival")
check(nrow(pc_normalize(p, "survival")$data) == 2, "survival paste expands subjects and keeps censoring status")
p <- pc_paste_cells(survival, "2", 1, 1, "survival")
check(p[1,1] == "2" && is.na(p[1,2]), "survival supports staged incomplete subject entry")
check(errors(pc_paste_cells(survival, "2\t4\tA", 1, 1, "survival")), "invalid survival status is rejected")
check(errors(pc_paste_cells(survival, "2\t1\tA\t9", 1, 1, "survival")), "survival paste cannot create a fourth column")
p <- pc_paste_cells(pc_blank("multiple"), 'Subject\tGroup\tA\tB\r\n001\tΔ\t1\t2\r\n002\t#1\t3\t4\r\n',1,1,"multiple",TRUE)
check(identical(p$Subject[1:2],c("001","002")) && identical(p$Group[1:2],c("Δ","#1")) && p$B[2]=="4", "multiple-variable tables retain text labels and leading zeroes beside measurements")

auto <- pc_grid_paste(base, "Control\tDrug A\r\n0\t-0.5\r\n2\t3.2e-04\r\n", 1, 1, "column")
check(auto$headers && auto$rows == 2L && auto$columns == 2L && identical(names(auto$table),c("Control","Drug A")) &&
  auto$table[1,1] == "0" && auto$table[2,2]=="3.2e-04", "auto recognizes labels over numeric Excel measurements")
auto <- pc_grid_paste(base, "10 min\t4 h\t22 h\r\n12\t20\t59", 1, 1, "column")
check(auto$headers && identical(names(auto$table),c("10 min","4 h","22 h")), "time point headings with units are recognized")
auto <- pc_grid_paste(base, "A1\tD2\n12\t\n\t13", 1, 2, "column")
check(auto$headers && identical(names(auto$table),c("A","A1","D2")) && is.na(auto$table[2,2]), "automatic headings support a column offset and missing values")
auto <- pc_grid_paste(base, "1\t2\n3\t4", 1, 1, "column")
check(!auto$headers && auto$rows==2L && identical(names(auto$table),names(base)) && auto$table[1,1]=="1", "auto never treats a numeric row as names")
check(!pc_grid_paste(base,"\t\n1\t2",1,1,"column")$headers, "auto retains an empty first row")
check(errors(pc_grid_paste(base,"Mean\tSE\n1\t2",2,1,"column")), "starting below row one never silently renames columns")
check(errors(pc_grid_paste(base,"Control\t-0.45\n1\t2",1,1,"column")), "mixed observations and labels cannot silently become column names")
check(all(vapply(c("NA","NaN","N/A","Inf","ND","#DIV/0!","#N/A","#VALUE!","1.5%","-2e3"),function(x)
  errors(pc_grid_paste(base,paste0("A\t",x,"\n1\t2"),1,1,"column")),logical(1))), "auto never drops missing markers, numeric values, or Excel errors as headings")
check(errors(pc_grid_paste(base,"A\tA\n1\t2",1,1,"column")), "auto does not silently rename duplicate headings")
check(errors(pc_grid_paste(base,"A\tB\n1\t2",1,1,"column","data")) && errors(pc_grid_paste(base,"A\tB\n1\t2",1,1,"column",FALSE)),
  "data mode and legacy FALSE never infer headings")
check(all(vapply(list("headers",TRUE),function(m) identical(names(pc_grid_paste(base,"10\t20\n1\t2",2,1,"column",m)$table),c("10","20")),logical(1))),
  "explicit headings and legacy TRUE allow numeric headings at an offset")
check(errors(pc_grid_paste(base,"1",1,1,"column","unknown")), "unknown paste mode cannot silently change data")
auto <- pc_grid_paste(xy,"\tSignal\tReference\n0\t1\t2",1,1,"xy")
check(auto$headers && identical(names(auto$table),c(names(xy)[1],"Signal","Reference")), "blank X heading inherits the current X name")
auto <- pc_grid_paste(pc_xy_replicates(xy,2), "Dose\tVehicle\tVehicle\tDrug\t\r\n0\t1\t2\t3\t4",1,1,"xy")
check(auto$headers && auto$rows==1 && auto$columns==5 && identical(pc_xy_structure(auto$table)$groups,c("Vehicle","Drug")) &&
  auto$table[1,5]=="4", "repeated and Excel merged headings align with configured Y replicate groups")
check(errors(pc_grid_paste(xy,"Dose\tA\tA\n0\t1\t2",1,1,"xy")), "repeated headings cannot invent an XY replicate layout")
check(errors(pc_grid_paste(reps,"Dose\tA\tA\tA\tA\n0\t1\t2\t3\t4",1,1,"xy")), "repeated headings cannot merge distinct replicate groups")
check(errors(pc_grid_paste(reps,"Dose\tA1\tA2\tB1\tB2\n0\t1\t2\t3\t4",1,1,"xy")),
  "distinct column headings cannot silently split configured XY replicates into independent curves")
check(errors(pc_grid_paste(reps,"Dose\tA [rep 1]\tA [rep 2]\tA [rep 3]\tA [rep 4]\n0\t1\t2\t3\t4",1,1,"xy","headers")),
  "explicit headings cannot silently change the existing number of replicates")
auto <- pc_grid_paste(grouped,"Day 1\tGroup A\t1\nDay 2\tGroup B\t2",1,1,"grouped")
check(!auto$headers && auto$table[1,1]=="Day 1" && auto$table[1,3]=="1", "grouped text factors in observations always remain data")
check(pc_grid_paste(grouped,"Time\tTreatment\tValue\nDay 1\tVehicle\t1",1,1,"grouped")$headers, "grouped headings are recognized above numeric measures")
check(!pc_grid_paste(grouped,"Time\tTreatment\nDay 1\tVehicle",1,1,"grouped")$headers, "a block of text factors alone retains every row")
check(pc_grid_paste(counts,"Group\tYes\tNo\nVehicle\t2\t3",1,1,"contingency")$headers, "category labels are distinct from count headings")
check(pc_grid_paste(survival,"Time\tStatus\tGroup\n5\t0\tuntreated",1,1,"survival")$headers, "survival headings use time and censoring values as evidence")
check(!pc_grid_paste(survival,"Vehicle\nControl",1,3,"survival")$headers, "a Group-only survival paste keeps the first group")
check(!pc_grid_paste(pc_blank("multiple"),"S1\tControl\nS2\tTest",1,1,"multiple")$headers, "text in samples and groups remains an observation")

check(errors(pc_grid_paste(xy,"Dose\tA [rep 1]\tA [rep 2]\n0\t1\t2",1,1,"xy")),
  "headings cannot merge two independent curves into one replicated curve")
ids <- pc_grid_paste(pc_blank("multiple"), "Control\r\n001\r\n002", 1, 1, "multiple")
check(!ids$headers && identical(ids$table[[1]][1:3], c("Control","001","002")),
  "a sample name followed by numeric identifiers stays aligned with its measurements")
ids <- pc_grid_paste(pc_blank("multiple"), "Subject\r\n001\r\n002", 1, 1, "multiple", "headers")
check(ids$headers && identical(ids$table$Subject[1:2], c("001","002")),
  "multiple-variable tables accept explicitly selected column names")

clear <- pc_grid_edit(base, "column", "clear", 2, 2, 2, 1)
check(identical(clear$table, data.frame(A = as.character(1:3), B = c("4", NA, NA))),
  "clearing a rectangle keeps its rows and neighboring observations aligned")
check(all(is.na(pc_grid_edit(base, "column", "clear", 1, 1, 3, 2)$table)),
  "clearing all values leaves a valid empty worksheet")
for (values in list(c(NA, "2", NA), c("1", NA, "3"), rep(NA_character_, 3))) {
  single <- data.frame(A = values, stringsAsFactors = FALSE)
  check(identical(pc_decode_project(pc_project(single, pc_defaults()))$table, single),
    "a one-column study preserves cleared cells and row positions on reopen")
}
check(errors(pc_grid_edit(base, "column", "delete_rows", 1, 1, 2, 1)) &&
      errors(pc_grid_edit(base, "column", "delete_rows", 1, 1, 3, 2)),
  "row deletion requires whole rows and preserves at least one row")
check(all(vapply(list(0, -1, 1.5, Inf, NA_real_, "2", NULL, 1:2, .Machine$integer.max), function(x)
  errors(pc_grid_edit(base, "column", "clear", x, 1, 1, 1)) &&
  errors(pc_grid_edit(base, "column", "clear", 1, x, 1, 1)) &&
  errors(pc_grid_edit(base, "column", "clear", 1, 1, x, 1)) &&
  errors(pc_grid_edit(base, "column", "clear", 1, 1, 1, x)), logical(1))),
  "invalid range coordinates and sizes reject before indexing")
check(errors(pc_grid_edit(base, "column", "clear", 3, 1, 2, 1)) &&
      errors(pc_grid_edit(base, "column", "insert_above", 1, 2, 1, 2)) &&
      errors(pc_grid_edit(base, "column", "unexpected", 1, 1, 1, 1)),
  "overhanging blocks and unknown actions cannot edit a worksheet")
aligned <- pc_paste_cells(reps, "0\t1\t2\t3\t4\n1\t5\t6\t7\t8", 1, 1, "xy")
check(errors(pc_grid_edit(aligned, "xy", "clear", 1, 1, 1, 1)) &&
      errors(pc_grid_edit(grouped, "grouped", "clear", 1, 1, 1, 2)),
  "clearing cannot orphan populated Y values or grouped observations")
y <- pc_grid_edit(aligned, "xy", "clear", 1, 2, 2, 2)$table
check(identical(y[c(1,4,5)], aligned[c(1,4,5)]) && all(is.na(y[1:2,2:3])) && pc_xy_structure(y)$n == 2,
  "clearing XY replicates preserves X, neighboring series and replicate structure")
check(errors(pc_grid_edit(counts, "contingency", "clear", 1, 2, 1, 1)) &&
      errors(pc_grid_edit(counts, "contingency", "delete_rows", 1, 1, 1, ncol(counts))),
  "count tables reject missing counts and deleting down to one category")
insert <- pc_grid_edit(counts, "contingency", "insert_below", 1, 1, 2, 1)
check(insert$row == 3 && insert$rows == 2 && insert$columns == ncol(counts) &&
      all(insert$table[3:4, -1] == "0") && !anyDuplicated(insert$table[[1]]),
  "inserting below the final selection adds whole categories with labeled zero counts")
deleted <- pc_grid_edit(insert$table, "contingency", "delete_rows", 3, 1, 2, ncol(counts))
check(identical(deleted$table, pc_check_table(counts)) && deleted$row == 2 && deleted$rows == 1 && deleted$columns == ncol(counts),
  "deleting trailing rows selects the last remaining row")

check(identical(pc_grid_column_rules(aligned, "xy"), list(fixed = 1L, unit = 2L, minimum = 3L)) &&
      identical(pc_grid_column_rules(grouped, "grouped"), list(fixed = 2L, unit = 1L, minimum = 3L)) &&
      identical(pc_grid_column_rules(counts, "contingency"), list(fixed = 1L, unit = 1L, minimum = 3L)) &&
      identical(pc_grid_column_rules(survival, "survival"), list(fixed = 3L, unit = 1L, minimum = 3L)),
  "grid metadata reports protected, replicate and minimum widths in physical columns")
check(pc_grid_column_rules(NULL, NULL)$fixed == 0 &&
      pc_grid_column_rules(base, "unknown")$fixed == ncol(base) &&
      pc_grid_column_rules(aligned[-2], "xy")$fixed == ncol(aligned) - 1L &&
      pc_grid_column_rules(base, "grouped")$fixed == ncol(base),
  "missing or incompatible grid layouts disable column edits during redraw")
left <- pc_grid_edit(base, "column", "insert_left", 2, 1, 1, 2)
check(identical(left$table[3:4], base) && all(is.na(left$table[1:2])) &&
      left$row == 1 && left$rows == nrow(base) && left$column == 1 && left$columns == 2,
  "left insertion reserves the selected width and returns full-height empty columns")
middle <- pc_grid_edit(left$table, "column", "delete_columns", 1, 2, nrow(base), 2)
check(identical(middle$table, left$table[c(1, 4)]) && middle$column == 2 && middle$columns == 1 &&
      middle$row == 1 && middle$rows == nrow(base),
  "deleting a middle block preserves headings and selects the next column")
right <- pc_grid_edit(middle$table, "column", "insert_right", 1, 2, 1, 1)
check(right$column == 3 && identical(right$table[1:2], middle$table) &&
      all(is.na(right$table[[3]])) && !anyDuplicated(names(right$table)),
  "appending after a deletion cannot overwrite a surviving auto-named column")
check(errors(pc_grid_edit(base, "column", "delete_columns", 1, 1, 2, 1)) &&
      errors(pc_grid_edit(base, "column", "delete_columns", 1, 1, 3, 2)) &&
      errors(pc_grid_edit(base, "multiple", "delete_columns", 1, 1, 3, 2)),
  "deleting requires whole columns and keeps at least one column in a variable-width table")
meta <- pc_check_table(data.frame(ID = c("001", "002"), Value = c("4.00", "0")))
check(identical(pc_grid_edit(meta, "multiple", "insert_right", 2, 1, 1, 1)$table[c(1,3)], meta) &&
      identical(pc_grid_edit(meta, "multiple", "delete_columns", 1, 1, 2, 1)$table, meta[2]),
  "multiple-variable tables can insert next to text or delete it without altering adjacent data")
check(errors(pc_grid_edit(grouped, "grouped", "insert_right", 1, 1, 1, 1)) &&
      errors(pc_grid_edit(grouped, "grouped", "insert_left", 1, 2, 1, 1)) &&
      errors(pc_grid_edit(grouped, "grouped", "delete_columns", 1, 2, nrow(grouped), 1)) &&
      errors(pc_grid_edit(grouped, "grouped", "delete_columns", 1, 3, nrow(grouped), ncol(grouped) - 2)),
  "grouped edits protect both factors and the last numeric replicate")
extra <- pc_grid_edit(grouped, "grouped", "insert_right", 1, 2, 1, 1)
check(extra$column == 3 && all(is.na(extra$table[[3]])) && identical(extra$table[-3], grouped),
  "a blank grouped replicate can go immediately after the two factors")
zero <- pc_grid_edit(counts, "contingency", "insert_right", 1, 1, 1, 1)
check(all(zero$table[[2]] == "0") && identical(zero$table[-2], counts) &&
      errors(pc_grid_edit(counts, "contingency", "delete_columns", 1, 2, nrow(counts), 1)) &&
      errors(pc_grid_edit(zero$table, "contingency", "delete_columns", 1, 1, nrow(counts), 1)),
  "new counts start at zero and edits preserve categories and at least two count columns")
check(all(vapply(c("insert_left", "insert_right", "delete_columns"), function(action)
  errors(pc_grid_edit(survival, "survival", action, 1, 3, nrow(survival), 1)), logical(1))),
  "survival tables never add or drop a column")
extra <- pc_grid_edit(aligned, "xy", "insert_right", 1, 1, 1, 1)
check(extra$column == 2 && extra$columns == 2 && all(is.na(extra$table[2:3])) &&
      identical(extra$table[-(2:3)], aligned) && pc_xy_structure(extra$table)$n == 2,
  "inserting next to X creates a whole series and avoids collisions with the X heading")
reserved <- c("Column 3", "Series 4", "Series 5 [rep 2]")
check(names(pc_grid_edit(base, "column", "insert_left", 1, 1, 1, 1, reserved)$table)[1] == "Column 4" &&
      identical(names(pc_grid_edit(aligned, "xy", "insert_right", 1, 2, 1, 1, reserved)$table)[4:5],
        c("Series 6 [rep 1]", "Series 6 [rep 2]")),
  "generated headings skip reserved column names, series names and replicate names")
grown <- pc_grid_paste(base, "7\t8", 1, 2, "column", reserved = "Column 3")$table
check(names(grown)[3] != "Column 3" && grown[1,3] == "8", "automatic paste growth skips retired headings")
grown <- pc_grid_paste(aligned, "7\t8", 1, 5, "xy", reserved = c("Series 3 new", "Series 3 new new [rep 2]"))$table
check(!any(pc_xy_structure(grown)$groups %in% c("Series 3", "Series 3 new", "Series 3 new new")) &&
      pc_xy_structure(grown)$n == 2 && grown[1,6] == "8", "paste avoids collisions with retired replicate names and base names")
grown <- pc_grid_paste(base, "B\tColumn 3\n7\t8", 1, 2, "column", mode="headers", reserved="Column 3")$table
check(identical(names(grown), c("A", "B", "Column 3")), "explicit pasted headings take precedence over automatic naming")
left <- pc_grid_edit(aligned, "xy", "insert_left", 2, 3, 1, 2)
right <- pc_grid_edit(aligned, "xy", "insert_right", 2, 3, 1, 2)
check(left$column == 2 && left$columns == 4 && identical(left$table[-(2:5)], aligned) &&
      right$column == 6 && right$columns == 4 && identical(right$table[-(6:9)], aligned) &&
      identical(pc_xy_structure(left$table)$n, 2L) && identical(pc_xy_structure(right$table)$n, 2L),
  "a selection straddling two Y series inserts two complete series on either side")
check(errors(pc_grid_edit(aligned, "xy", "insert_left", 1, 1, 1, 1)) &&
      all(vapply(list(c(1, 1), c(2, 1), c(3, 2), c(2, 4)), function(block)
        errors(pc_grid_edit(aligned, "xy", "delete_columns", 1, block[1], nrow(aligned), block[2])), logical(1))),
  "X stays first and deletes cannot remove X, split a series or leave no Y")
remaining <- pc_grid_edit(right$table, "xy", "delete_columns", 1, 6, nrow(aligned), 4)
check(identical(remaining$table, aligned) && remaining$column == 4 && remaining$columns == 2,
  "removing trailing XY series selects the preceding complete series")
single_rep <- xy
names(single_rep)[-1] <- paste0(names(xy)[-1], " [rep 1]")
check(endsWith(names(pc_grid_edit(single_rep, "xy", "insert_left", 1, 2, 1, 1)$table)[2], " [rep 1]") &&
      pc_xy_structure(pc_grid_edit(xy, "xy", "insert_right", 1, 2, 1, 1)$table)$n == 1,
  "both marked and unmarked singleton Y headings retain their format")
wide <- as.data.frame(matrix(NA_character_, 1, 49))
check(ncol(pc_grid_edit(wide, "column", "insert_right", 1, 49, 1, 1)$table) == 50 &&
      errors(pc_grid_edit(wide, "column", "insert_left", 1, 1, 1, 2)) &&
      errors(pc_grid_edit(pc_xy_replicates(xy, 24), "xy", "insert_right", 1, 2, 1, 1)),
  "the 50-column limit counts all inserted subcolumns")

shiny::testServer(app, {
  # Explicit fixture: production startup is intentionally empty.
  raw(pc_example("column")$table);sheet_name("Treatment groups");project_name("Example study");document_open(TRUE)
  do.call(session$setInputs, pc_defaults()); session$flushReact()
  send_paste <- function(text, row = 1, column = 1, headers = FALSE, identity = grid_identity()) {
    session$setInputs(grid_paste = c(identity, list(text = text, row = row, column = column, headers = headers, nonce = runif(1))))
    session$flushReact()
  }
  before_large <- raw()
  original_history <- data_history()
  large <- data.frame(a = rep(strrep("1", 498), 10000L))
  check(nchar(pc_table_text(large)) > 5e6 && errors(commit_data(large, "paste cells")) &&
    identical(raw(), before_large) && identical(data_history(), original_history),
    "saved-table size includes quoting and an oversized paste leaves data and history unchanged")
  rm(large)
  before <- raw(); old <- grid_identity()
  send_paste("100\t200\n300\t400", 2, 1)
  check(raw()[2,1] == "100" && raw()[3,2] == "400" && raw()[1,1] == before[1,1], "grid server applies an anchored block atomically")
  check(length(data_history()$D1$undo) == 1 && tail(data_history()$D1$undo, 1)[[1]]$label == "paste cells", "a whole block is one undo action")
  pasted <- raw(); send_paste("900", identity = old)
  check(identical(raw(), pasted) && length(data_history()$D1$undo) == 1, "stale table token rejects a delayed clipboard block")
  send_paste("900", identity = list(sheet = "D99", token = grid_identity()$token))
  check(identical(raw(), pasted), "a block from another worksheet cannot change the active table")
  send_paste("1\tinvalid")
  check(identical(raw(), pasted) && length(data_history()$D1$undo) == 1, "rejected clipboard data leaves observations and history unchanged")
  send_paste('4\t5\r\n6\t"7"8\r\n')
  check(identical(raw(), pasted) && length(data_history()$D1$undo) == 1, "malformed final cell leaves the previous value and undo history intact")
  session$setInputs(undo_data = 1); session$flushReact()
  check(identical(raw(), before), "one undo restores every overwritten cell")
  session$setInputs(redo_data = 1); session$flushReact()
  check(identical(raw(), pasted), "one redo reapplies the complete block")
  send_paste("Vehicle\tDrug\n10\t20", headers = TRUE)
  check(identical(names(raw())[1:2], c("Vehicle", "Drug")) && raw()[1,1] == "10", "header mode reaches the server from grid payload")
  session$setInputs(undo_data = 2); session$flushReact()
  check(identical(raw(), pasted), "undo restores renamed headers with their previous observations")
  # Excel for Mac copied this range with CRLF separators and no final line break.
  excel <- "Control\tLow dose\tHigh dose\r\n0\t2.5\t3\r\n4\t\t6\r\n7\t8\t9"
  send_paste(excel, headers = "auto")
  check(identical(names(raw())[1:3], c("Control","Low dose","High dose")) &&
    raw()[1,1] == "0" && is.na(raw()[2,2]) && raw()[3,3] == "9", "Mac Excel range reaches the server with names, blanks and zeros intact")
  expanded <- raw()
  send_paste("7\t8\r\n9\t10", 2, 3, headers = "auto")
  check(ncol(raw()) == 4 && raw()[2,3] == "7" && raw()[3,4] == "10" && identical(raw()[1:2], expanded[1:2]), "offset multi-row paste expands the table and preserves neighbors")
  session$setInputs(undo_data = 3); session$flushReact()
  check(identical(raw(), expanded), "undo removes only the extra cells and column")
  session$setInputs(undo_data = 4); session$flushReact()
  check(identical(raw(), pasted), "undo after repeated paste restores all original data and headings")

  reply <- new.env()
  session$sendCustomMessage <- function(type, message) {
    if (type == "rdatacraft-grid-edit-result") reply$result <- message
  }
  send_edit <- function(action, row, column, rows, columns, identity = grid_identity()) {
    reply$result <- NULL
    session$setInputs(grid_edit = c(identity, list(action = action, row = row, column = column,
      rows = rows, columns = columns, nonce = runif(1))))
    session$flushReact()
    reply$result
  }
  original <- grid_identity()
  h <- length(data_history()$D1$undo)
  result <- send_edit("clear", 2, 1, 2, 2)
  cleared <- raw()
  check(result$ok && identical(result$token, grid_identity()$token) && !identical(result$token, original$token) &&
        all(is.na(cleared[2:3, 1:2])) && length(data_history()$D1$undo) == h + 1,
    "clearing a range commits once and returns the refreshed grid token")
  previous <- data_history()
  check(send_edit("clear", 2, 1, 2, 2)$ok && identical(data_history(), previous),
    "clearing an already empty block creates no undo entry")
  other <- grid_identity()
  other$sheet <- "D2"
  expired <- grid_identity()
  expired$generation <- expired$generation + 1L
  check(all(vapply(list(original, other, expired), function(id)
    identical(send_edit("delete_rows", 1, 1, 1, ncol(raw()), id)$ok, FALSE), logical(1))) &&
    identical(raw(), cleared) && identical(data_history(), previous),
    "stale token, worksheet and study generation cannot delete current rows")
  session$setInputs(grid_edit = c(grid_identity(), list(action = "delete_rows", rows = 1, column = 1, columns = ncol(raw()))))
  check(identical(reply$result$ok, FALSE) && identical(raw(), cleared) && identical(data_history(), previous),
    "a missing row index cannot be inferred from a similarly named row count")
  session$setInputs(undo_data = 5)
  check(identical(raw(), pasted), "Undo restores the exact block after clearing")
  session$setInputs(redo_data = 2)
  check(identical(raw(), cleared), "Redo clears that block again")
  result <- send_edit("insert_above", 2, 2, 2, 1)
  inserted <- raw()
  check(result$ok && result$row == 2 && result$column == 1 && result$rows == 2 && result$columns == ncol(raw()) &&
        identical(inserted[[1]][-(2:3)], cleared[[1]]) && all(is.na(inserted[2:3, ])),
    "inserting above a narrow selection returns the new full-width rows")
  result <- send_edit("delete_rows", 2, 1, 2, ncol(raw()))
  check(result$ok && identical(raw(), cleared) && result$row == 2 && result$rows == 1,
    "deleting a selected block of rows restores the original row order")
  session$setInputs(undo_data = 6)
  check(identical(raw(), inserted), "one Undo restores all deleted rows")
  session$setInputs(undo_data = 7)
  check(identical(raw(), cleared), "one Undo reverses a multi-row insertion")
  original <- grid_identity()
  h <- length(data_history()$D1$undo)
  result <- send_edit("insert_right", 2, 1, 1, 2)
  inserted <- raw()
  check(result$ok && result$row == 1 && result$rows == nrow(cleared) && result$column == 3 &&
        result$columns == 2 && identical(result$token, grid_identity()$token) &&
        identical(inserted[-(3:4)], cleared) && all(is.na(inserted[3:4])) &&
        length(data_history()$D1$undo) == h + 1,
    "inserting two columns commits one edit and returns the new full-height selection")
  previous <- data_history()
  check(!send_edit("delete_columns", 1, 1, nrow(raw()), 1, original)$ok &&
        !send_edit("delete_columns", 1, 1, nrow(raw()) - 1, 1)$ok &&
        identical(raw(), inserted) && identical(data_history(), previous),
    "stale or partial column deletes leave data and history unchanged")
  result <- send_edit("delete_columns", 1, 1, nrow(raw()), 2)
  removed <- raw()
  check(result$ok && result$column == 1 && result$columns == 1 && identical(removed, inserted[-(1:2)]) &&
        length(data_history()$D1$undo) == h + 2,
    "deleting several populated columns is a single edit")
  session$setInputs(undo_data = 8)
  check(identical(raw(), inserted), "one Undo restores all deleted columns and their contents")
  session$setInputs(undo_data = 9)
  check(identical(raw(), cleared), "one Undo reverses a multi-column insertion")
  session$setInputs(redo_data = 3)
  check(identical(raw(), inserted), "Redo restores the inserted headings in the same order")
  session$setInputs(redo_data = 4)
  check(identical(raw(), removed), "Redo reapplies the entire column deletion")
})
shiny::testServer(app, {
  s <- pc_defaults(); s$layout <- "xy"; s$method <- "linear"; s$graph <- "scatter"
  s$group1 <- "A"; s$group2 <- "B"; s$xy_compare_group2 <- "Column 4"
  raw(pc_check_table(data.frame(X=1:3, A=c(1,3,4), B=c(3,4,6), "Column 4"=2:4, check.names=FALSE)))
  document_open(TRUE); do.call(session$setInputs,s)
  session$setInputs(grid_edit=c(grid_identity(),list(action="delete_columns",row=1,column=4,rows=3,columns=1)))
  session$setInputs(grid_paste=c(grid_identity(),list(text="14\t19",row=1,column=3,headers="data")))
  check(ncol(raw()) == 4 && raw()[1,4] == "19" && !"Column 4" %in% names(raw()),
    "pasting after an XY deletion cannot reactivate a missing comparison series")
})
cat(checks, "direct-grid-paste checks passed.\n")
