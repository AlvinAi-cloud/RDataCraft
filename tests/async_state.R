# Exercise native recovery and fit events without opening a desktop window.
library(shiny)
for (script in c("data","analysis","plot","project","background","recovery"))
  source(paste0("R/",script,".R"))
checks <- 0L
check <- function(value,label) {
  if(!isTRUE(value)) stop("FAIL: ",label,call.=FALSE)
  checks <<- checks+1L
  cat("PASS:",label,"\n")
}
scratch <- tempfile("rdc-recovery-")
dir.create(scratch)
own <- file.path(scratch,paste0(Sys.getpid(),"-test.rdcraft"))
Sys.setenv(RDATACRAFT_RECOVERY_FILE=own)
recovery_server <- function(input,output,session) {
  revision <- reactiveVal(0L)
  dirty <- reactiveVal(FALSE)
  saved <- reactiveVal("saved")
  counts <- new.env()
  counts$calls <- 0L
  snapshot <- function() {
    counts$calls <- counts$calls+1L
    if(revision()==3L) stop("Incomplete edit")
    pc_project(pc_example("column")$table,pc_defaults(),study_name=paste("Study",revision()))
  }
  pc_recovery_server(input,output,session,dirty,snapshot,function() TRUE,NULL,saved,revision)
}
testServer(recovery_server,{
  session$flushReact()
  dirty(TRUE);revision(1L);session$flushReact();session$elapse(1000)
  revision(2L);session$flushReact();session$elapse(1000)
  check(counts$calls==0L && !file.exists(own),"intermediate edits do not build snapshots")
  session$elapse(1000)
  check(counts$calls==1L && pc_load_project(own)$study_name=="Study 2","one validated snapshot after the pause")
  revision(3L);session$flushReact();session$elapse(2000)
  check(counts$calls==2L && pc_load_project(own)$study_name=="Study 2","incomplete edit retains the last valid study")
  revision(4L);session$flushReact();session$elapse(2000)
  check(counts$calls==3L && pc_load_project(own)$study_name=="Study 4","recovery resumes after correction")
  dirty(FALSE);session$flushReact();session$elapse(2000)
  check(!file.exists(own),"confirmed clean study clears recovery")
})
unlink(scratch,recursive=TRUE)

engine <- pc_r_engine
fail_start <- TRUE
pc_r_engine <- function() if(fail_start) stop("Synthetic startup failure") else engine()
x <- 10^seq(-2,2,length.out=14)
n <- pc_normalize(data.frame(X=x,A=8+92*x/(5+x)+sin(seq_along(x))*.5),"xy")
s <- modifyList(pc_defaults(),list(layout="xy",graph="scatter",method="threepl",group1="A",profile_ci=FALSE))
fit_server <- function(input,output,session) {
  fits <- pc_fit_service(session,input,output,function() n,function() s)
  layout <- reactive(tryCatch(fits$sync(n,s),error=conditionMessage))
}
testServer(fit_server,{
  session$flushReact()
  check(!is.null(fits$state()$id) && !fits$state()$pending && layout()=="Synthetic startup failure",
        "startup failure keeps retry identity and reaches linked layouts")
  fail_start <<- FALSE
  session$setInputs(retry_fit=1L)
  check(isTRUE(fits$state()$pending) && grepl("Wait for",layout()),"retry starts a real background worker")
  session$setInputs(stop_fit=1L)
  check(!fits$state()$pending && layout()=="Calculation stopped.","cancelled fit is not rerun on the UI thread")
  session$setInputs(retry_fit=2L)
  check(fits$state()$pending && grepl("Wait for",layout()),"linked layout notices retry")
  deadline <- Sys.time()+30
  while(fits$state()$pending && Sys.time()<deadline) {later::run_now(.1);session$flushReact()}
  check(!is.null(fits$state()$value) && identical(layout(),fits$state()$value),"linked layout receives the finished fit without another user edit")
})
cat(checks,"async state checks passed\n")
