# A single active child per queue. Switches and cancellations invalidate late replies.
pc_analysis_worker <- function(session,limit=1200) {
  active <- NULL
  current <- shiny::reactiveVal(NULL)
  progress <- shiny::reactiveVal("")
  clean <- function() {
    old <- active
    active <<- NULL
    if(!is.null(old)) {
      try(if(old$proc$is_alive()) {old$proc$kill();old$proc$wait(1500)},silent=TRUE)
      unlink(old$dir,recursive=TRUE)
    }
  }
  finish <- function(id,answer) {
    if(!identical(id,active$id)) return()
    force(answer)
    clean()
    progress("")
    current(c(list(id=id,pending=FALSE),answer))
  }
  poll <- function(id) {
    if(!identical(id,active$id)) return()
    tryCatch({
      d <- active$dir
      elapsed <- as.numeric(difftime(Sys.time(),active$start,units="secs"))
      if(elapsed>limit) stop("Analysis timed out. Try fewer refits or a simpler model.")
      if(active$proc$is_alive()) {
        log <- file.path(d,"progress.txt")
        stage <- if(file.exists(log)) readLines(log,n=1,warn=FALSE) else "Starting R"
        if(length(stage)) progress(paste0(stage," · ",floor(elapsed)," s"))
        later::later(function() poll(id),.2)
      } else {
        file <- file.path(d,"output.rds")
        if(!file.exists(file)) stop("The calculation process exited without a result. Check the R runtime and retry.")
        finish(id,readRDS(file))
      }
    },error=function(e) finish(id,list(value=NULL,error=conditionMessage(e))))
  }
  start <- function(id,n,s,result=NULL,opt=NULL) {
    force(id)
    clean()
    dir <- tempfile("rdc-analysis-")
    tryCatch({
      if(!dir.create(dir,mode="0700")) stop("Cannot create the analysis scratch directory.")
      root <- normalizePath(getwd(),winslash="/")
      worker <- file.path(root,"scripts","analysis_worker.R")
      if(!is.null(result)) {result$model<-NULL;result$curve<-NULL;result$survival_fit<-NULL}
      saveRDS(list(n=n,settings=s,root=root,result=result,opt=opt),file.path(dir,"input.rds"))
      args <- if(.Platform$OS.type=="windows") c("--vanilla",worker,dir) else c("--vanilla","--slave",paste0("--file=",worker),"--args",dir)
      proc <- processx::process$new(pc_r_engine(),args,wd=dir,stdout=file.path(dir,"process.log"),stderr="2>&1",
        cleanup_tree=TRUE,env=c("current",R_LIBS_USER=paste(.libPaths(),collapse=.Platform$path.sep)))
      active <<- list(proc=proc,id=id,dir=dir,start=Sys.time())
      progress("Starting R…")
      current(list(id=id,pending=TRUE,value=NULL,error="Calculation in progress. Wait for the current result."))
      later::later(function() poll(id),.1)
    },error=function(e) {
      # A replacement can fail after its predecessor has been stopped. Never
      # leave that predecessor marked as running, or lose the ID needed to retry.
      clean()
      unlink(dir,recursive=TRUE)
      progress("")
      current(list(id=id,pending=FALSE,value=NULL,error=conditionMessage(e)))
      stop(e)
    })
    invisible(NULL)
  }
  cancel <- function() {
    if(!is.null(active)) finish(active$id,list(value=NULL,error="Calculation stopped."))
  }
  reset <- function() {clean();progress("");current(NULL)}
  session$onSessionEnded(clean)
  list(start=start,current=current,cancel=cancel,progress=progress,reset=reset)
}

pc_analysis_key <- function(n,s) {
  keys <- c("method","group1","group2","correction","null_mean","fit_weight","fit_replicates","fit_scope","fit_mode","fit_constraints","profile_ci",grep("^pca_",names(s),value=TRUE))
  if(n$layout=="multiple") keys <- c(keys,"log_x","log_y")
  digest::digest(list(n,s[intersect(keys,names(s))]),algo="xxhash64")
}

pc_fit_service <- function(session,input,output,normalized,settings) {
  job <- pc_analysis_worker(session)
  generation <- shiny::reactiveVal(0L)
  memo <- list()
  sync <- function(n,s) {
    key <- pc_analysis_key(n,s)
    if(!is.null(memo[[key]])) return(memo[[key]])
    running <- shiny::isolate(job$current())
    if(!is.null(running) && startsWith(running$id,paste0(key,"-"))) {
      # A linked layout needs to redraw when this fit finishes. Never run the
      # same fit on the UI thread after cancellation or a failed background job.
      running <- job$current()
      if(isTRUE(running$pending)) stop("Wait for the current fit to finish.")
      if(!is.null(running$error)) stop(running$error)
      return(running$value)
    }
    result <- pc_analyze(n,s$method,s$group1,s$group2,s)
    memo[[key]] <<- result
    memo <<- tail(memo,4L)
    result
  }
  state <- shiny::reactive({
    n <- normalized();s <- settings()
    key <- pc_analysis_key(n,s)
    async <- n$layout=="xy" && (s$method %in% pc_nonlinear_methods() || s$fit_mode=="global" && length(pc_fit_parameters(s$method))>0)
    id <- NULL
    tryCatch({
      if(!async || !is.null(memo[[key]])) {
        if(!is.null(shiny::isolate(job$current())) && shiny::isolate(job$current())$pending) job$reset()
        list(value=sync(n,s),error=NULL,pending=FALSE)
      } else {
        id <- paste(key,generation(),sep="-")
        if(!identical(shiny::isolate(job$current())$id,id)) job$start(id,n,s)
        z <- job$current()
        if(!is.null(z$value)) {memo[[key]] <<- z$value;memo <<- tail(memo,4L)}
        z
      }
    },error=function(e) list(id=id,error=conditionMessage(e),value=NULL,pending=FALSE))
  })
  shiny::observeEvent(input$stop_fit,job$cancel())
  shiny::observeEvent(input$retry_fit,generation(generation()+1L))
  # Controls are persistent (never nested in a repeatedly refreshed HTML result).
  output$fit_running <- shiny::reactive(isTRUE(state()$pending))
  output$fit_failed <- shiny::reactive(!isTRUE(state()$pending) && !is.null(state()$error) && !is.null(state()$id))
  output$fit_stage <- shiny::renderText(job$progress())
  for(id in c("fit_running","fit_failed","fit_stage")) shiny::outputOptions(output,id,suspendWhenHidden=FALSE)
  list(state=state,sync=sync,job=job,clear=function(){memo<<-list();job$reset();generation(shiny::isolate(generation())+1L)})
}
