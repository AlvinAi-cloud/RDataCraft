# Receives a private request written by RDataCraft, never a project file or user code.
folder <- commandArgs(trailingOnly=TRUE)[1]
response <- tryCatch({
  job <- readRDS(file.path(folder,"input.rds"))
  setwd(job$root)
  for(script in c("data","analysis","plot","report")) source(paste0("R/",script,".R"),local=TRUE)
  progress <- function(text) writeLines(text,file.path(folder,"progress.txt"))
  s <- job$settings
  if(is.null(job$opt)) {
    progress(if(identical(s$fit_mode,"global")) "Estimating shared parameters and intervals" else "Fitting curves and estimating uncertainty")
    value <- pc_analyze(job$n,s$method,s$group1,s$group2,s)
  } else {
    progress("Running analysis in R")
    value <- pc_run_tool(job$n,s,job$result,job$opt,progress)
  }
  list(value=value,error=NULL)
},error=function(e) list(value=NULL,error=conditionMessage(e)))
saveRDS(response,file.path(folder,"output.rds"))
