# No screen dimensions, platform dependencies or network services are required.
app <- source("app.R")$value
checks <- 0L
check <- function(x,label) {
  if(!isTRUE(x)) stop("FAIL: ",label,call.=FALSE)
  checks <<- checks+1L
  cat("PASS:",label,"\n")
}
x <- 1:12
tab <- pc_check_table(data.frame(X=x,A=x+sin(x)*.3,B=x+cos(x)*.4))
n <- pc_normalize(tab,"xy")
s <- modifyList(pc_defaults(),list(layout="xy",graph="scatter",group1="A",group2="B",method="linear",fit_scope="all"))
menu <- function(...) unname(pc_tool_menu(n,modifyList(s,list(...)))$choices)
check(setequal(menu(),c("shared","bootstrap","outliers")),"a single observation per time has no longitudinal tool")
check(!length(menu(method="descriptive")),"descriptive XY does not offer residual screening")
check(setequal(menu(fit_weight="inv_y2",method="fourpl"),c("inverse","outliers")),"weighted fits do not offer unweighted model comparisons or bootstrap")
check(setequal(menu(fit_replicates="mean"),"shared"),"mean fits omit individual residual analyses")
check(setequal(menu(method="threepl"),c("hill","shared","inverse","bootstrap","outliers")),"three-parameter tools match the dose-response model")
check(!"shared"%in%pc_tool_menu(pc_normalize(tab[1:2],"xy"),s)$choices,"single-series fits omit shared comparison")
check("mixed"%in%pc_tool_menu(pc_normalize(pc_xy_replicates(tab,2),"xy"),s)$choices,"subject subcolumns enable mixed effects")
shiny::testServer(app,{
  raw(tab);document_open(TRUE);do.call(session$setInputs,s);session$flushReact()
  run <- function(k) {
    session$setInputs(analysis_tools=k)
    session$setInputs(tool_kind="outliers",run_tool=k)
  }
  run(1L)
  check(isTRUE(analysis_tools$pending()),"additional analysis is pending")
  pending_id <- analysis_tools$id()
  # Shiny's download mock pumps the event loop and can finish the job before
  # the handler runs. Exercise the same handler directly while the worker is busy.
  during <- tempfile(fileext=".zip")
  error <- tryCatch({export_repro_file(during);""},error=conditionMessage)
  check(grepl("Wait for calculations",error) && !file.exists(during),"server prevents silent omission from ZIP")
  deadline <- Sys.time()+30
  while(analysis_tools$pending() && Sys.time()<deadline) {later::run_now(.1);session$flushReact()}
  check(identical(analysis_tools$current()$options$kind,"outliers"),"supplement becomes available without another edit")
  path <- output$export_repro
  check(file.exists(path) && any(grepl("supplementary",unzip(path,list=TRUE)$Name)),"ZIP includes supplementary output")
  session$setInputs(dismiss_tool=1L)
  check(analysis_tools$id()!=pending_id && is.null(analysis_tools$current()),"dismiss invalidates the supplementary context")
  run(2L); id <- analysis_tools$id()
  session$setInputs(fit_scope="selected")
  check(analysis_tools$id()!=id && !analysis_tools$pending() && is.null(analysis_tools$current()),"setting changes cancel obsolete work and invalidate replies")
})
cat(checks,"analysis workspace checks passed\n")
