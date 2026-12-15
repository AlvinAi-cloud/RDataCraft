# Small cross-platform ZIP32 writer. All paths are generated locally, with no
# user-controlled names. Stored entries avoid requiring an external zip command.
pc_store_zip <- function(root,path) {
  names <- list.files(root,recursive=TRUE,all.files=TRUE,no..=TRUE)
  if(length(names)>1000 || sum(file.size(file.path(root,names)))>256*1024^2 ||
     any(!grepl("^[a-zA-Z0-9_./-]+$",names))) stop("The reproducibility bundle is invalid or too large.")
  stream <- file(path,"wb")
  on.exit(close(stream))
  short <- function(x) writeBin(as.integer(x),raw(),size=2L,endian="little")
  long <- function(x) writeBin(as.integer(x),raw(),size=4L,endian="little")
  offset <- 0;central <- raw()
  for(name in names) {
    f <- file.path(root,name)
    data <- readBin(f,"raw",n=file.size(f))
    label <- charToRaw(name)
    crc <- rev(digest::digest(data,algo="crc32",serialize=FALSE,raw=TRUE))
    header <- c(short(c(20,0,0,0,33)),crc,long(rep(length(data),2L)),short(c(length(label),0)))
    local <- c(long(0x04034b50),header,label)
    central <- c(central,long(0x02014b50),short(20L),header,short(c(0,0,0)),long(c(0,offset)),label)
    writeBin(local,stream);writeBin(data,stream)
    offset <- offset+length(local)+length(data)
  }
  writeBin(c(central,long(0x06054b50),short(c(0,0,length(names),length(names))),long(c(length(central),offset)),short(0)),stream)
}

pc_repro_bundle <- function(path,tab=NULL,s=NULL,r=NULL,extra=NULL,advanced=NULL) {
  root <- tempfile("rdc-export-")
  if(!dir.create(root,mode="0700")) stop("Unable to stage the export.")
  on.exit(unlink(root,recursive=TRUE),add=TRUE)
  at <- function(...) file.path(root,...)
  copy <- function(from,to) if(!all(file.copy(from,to))) stop("Missing reproducibility file.")
  dir.create(at("R"));dir.create(at("reference"))
  modules <- c("data","workflows","table_edit","pca","analysis","statistics","regression","multifit",
    "fit_constraints","analysis_tools","plot","style","series","devices","graph_options","graphs",
    "xy_comparisons","analysis_display","report","reproduction")
  copy(paste0("R/",modules,".R"),at("R"))
  copy("scripts/reproduce.R",at("reproduce.R"));copy("LICENSE",root)
  packages <- c("ggplot2","jsonlite","svglite","survival")
  if(is.null(advanced)) {
    if(is.null(r)) stop("Wait for the active analysis to finish before exporting.")
    n <- pc_normalize(tab,s$layout)
    pc_write_results(at("reference"),n,s,r,extra)
    if(identical(extra$options$kind,"mixed")) packages <- c(packages,"nlme")
    s$fit_constraints <- pc_scale_fit_hill(s$fit_constraints,1/log(10))
    settings <- list(type="preset",equation=pc_equation(s$method),settings=s,tool=extra$options,
      constraints=pc_fit_constraints(s$fit_constraints),hill_units="Conventional coefficient n",version="0.7.1")
    text <- pc_table_text(tab)
  } else {
    a <- pc_r_records(list(advanced))[[1L]]
    res <- a$result
    text <- a$source_tsv
    packages <- unique(c(packages,pc_pkg_requirements(a$code,a$packages)))
    writeLines(enc2utf8(a$code),at("analysis.R"),useBytes=TRUE)
    settings <- list(type="advanced",title=a$title,source=a$source_name,created=a$created,
                     status=if(is.null(res)) "draft" else res$status,r_version=res$r_version,packages=res$packages)
    if(!is.null(res)) {
      writeLines(c(res$console,res$text),at("reference","console.txt"))
      for(i in seq_along(res$tables)) {
        d <- pc_read_text(res$tables[[i]]$data_tsv,"\t")
        write.csv(d,at("reference",paste0("table-",i,".csv")),row.names=FALSE,na="",fileEncoding="UTF-8")
      }
      if(nzchar(res$svg)) writeLines(res$svg,at("reference","figure.svg"),useBytes=TRUE)
      if(nzchar(res$pdf)) writeBin(jsonlite::base64_dec(res$pdf),at("reference","figure.pdf"))
    }
  }
  jsonlite::write_json(settings,at("settings.json"),auto_unbox=TRUE,digits=NA,null="null",na="null",pretty=TRUE)
  writeLines(enc2utf8(text),at("input.tsv"),useBytes=TRUE)
  writeLines(packages,at("packages.txt"))
  writeLines(c(R.version.string,capture.output(sessionInfo()),
    vapply(packages,function(k) paste(k,tryCatch(as.character(packageVersion(k)),error=function(e) "unavailable")),character(1))),at("versions.txt"))
  writeLines(c("RDataCraft v0.7.1 • Reproducible analysis",
    "This folder includes the selected input table. Check for confidential information before sharing.",
    "Use R with the dependencies in packages.txt. versions.txt records the export environment.",
    "Review all code before running. Extract the folder, open a terminal there and run",
    if(is.null(advanced)) "Rscript --vanilla reproduce.R" else "Rscript --vanilla reproduce.R --reviewed",
    "Compare rerun/ with reference/. Package and platform differences can affect rounding and fonts.",
    if(is.null(advanced)) "settings.json records the model, display and supplemental settings. The fit_constraints string controls refitting." else
      "analysis.R is custom code. settings.json records the saved run and package versions when available. Random scripts need an explicit seed for exact replay. Drafts have no calculated outputs.",
    "The RDataCraft engine is distributed under GPL-3.0. See LICENSE."),at("README.txt"),useBytes=TRUE)
  pc_store_zip(root,path)
}
