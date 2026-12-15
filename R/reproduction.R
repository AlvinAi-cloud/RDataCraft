# Also shipped verbatim in a standalone bundle. No Shiny session or live study.
pc_write_results <- function(path,n,s,r,extra=NULL) {
  dir.create(path,showWarnings=FALSE)
  at <- function(name) file.path(path,name)
  csv <- function(name,table) {
    if(is.data.frame(table) && nrow(table))
      write.csv(table,at(name),row.names=FALSE,na="",fileEncoding="UTF-8")
  }
  res <- pc_public_result(r)
  jsonlite::write_json(res,at("results.json"),auto_unbox=TRUE,null="null",na="null",digits=NA,pretty=TRUE)
  csv("analysis.csv",pc_analysis_results_csv(r,n,s))
  csv("summary.csv",pc_summary_results_csv(r,n,s))
  csv("coefficients.csv",pc_parameters_csv(r,n,s))
  csv("residuals.csv",r$diagnostics)
  csv("comparisons.csv",r$comparisons)
  csv("comparisons-by-X.csv",r$xy_comparisons)
  writeLines(enc2utf8(c(pc_methods_text(n,s,r,extra),"",r$notes,r$xy_comparison_notes,"",pc_review_analysis(n,s,r))),
             at("methods-and-checks.txt"),useBytes=TRUE)
  if(!is.null(extra)) {
    z <- extra$result
    csv("supplementary.csv",z$table)
    for(i in seq_along(z$extra)) csv(paste0("additional-",i,".csv"),z$extra[[i]])
    writeLines(enc2utf8(c(z$title,z$notes,names(z$extra))),at("supplementary-method.txt"),useBytes=TRUE)
  }
  # Preserve the actual display choices, including units and annotation family.
  figure <- pc_plot(n,s,r)
  ggplot2::ggsave(at("figure.svg"),figure,device=svglite::svglite,width=s$width,height=s$height,units="mm",bg="white")
  ggplot2::ggsave(at("figure.pdf"),figure,device=pc_pdf_device,width=s$width,height=s$height,units="mm",bg="white")
}

pc_replay_advanced <- function(tab,out) {
  ggplot2::theme_set(pc_theme(7))
  env <- new.env(parent=globalenv())
  env$data_raw <- tab
  env$data <- as.data.frame(lapply(tab,function(x) type.convert(x,as.is=TRUE)),check.names=FALSE)
  env$result <- list()
  console <- capture.output(sys.source("analysis.R",envir=env))
  z <- env$result
  writeLines(c(console,z$text),file.path(out,"console.txt"))
  for(i in seq_along(z$tables)) write.csv(z$tables[[i]],file.path(out,paste0("table-",i,".csv")),row.names=FALSE,na="")
  if(!is.null(z$plot)) {
    draw <- function() if(is.function(z$plot)) z$plot() else print(z$plot)
    svglite::svglite(file.path(out,"figure.svg"),width=3,height=3,pointsize=7)
    tryCatch(draw(),finally=grDevices::dev.off())
    pc_pdf_device(file.path(out,"figure.pdf"),width=3,height=3,pointsize=7)
    tryCatch(draw(),finally=grDevices::dev.off())
  }
}
