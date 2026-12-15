# RDataCraft v0.7.1 • Run from the extracted folder with Rscript --vanilla reproduce.R.
# Inspect this folder's code before running it. No installation or network access is required
# by the preset engine once the packages listed in packages.txt are installed.
options(encoding="UTF-8",device=function(...) grDevices::pdf(file=NULL,...))
if(!file.exists("settings.json")) stop("Set your working directory to the extracted folder.")
required <- readLines("packages.txt",warn=FALSE)
missing <- required[!vapply(required,requireNamespace,logical(1),quietly=TRUE)]
if(length(missing)) stop("Install the following packages in R first: ",paste(missing,collapse=", "))
for(f in c("data","analysis","plot","report","analysis_display","reproduction"))
  source(paste0("R/",f,".R"),encoding="UTF-8")
spec <- jsonlite::read_json("settings.json",simplifyVector=FALSE)
tab <- pc_read_text(paste(readLines("input.tsv",encoding="UTF-8",warn=FALSE),collapse="\n"),"\t")
out <- "rerun"
dir.create(out,showWarnings=FALSE)
if(spec$type=="advanced") {
  if(!"--reviewed" %in% commandArgs(trailingOnly=TRUE))
    stop("Review analysis.R first. To run this custom code use Rscript --vanilla reproduce.R --reviewed")
  pc_replay_advanced(tab,out)
} else {
  s <- spec$settings
  s$fit_constraints <- pc_scale_fit_hill(s$fit_constraints,log(10))
  n <- pc_normalize(tab,s$layout)
  r <- pc_analyze(n,s$method,s$group1,s$group2,s)
  r <- pc_xy_attach_comparisons(r,pc_xy_comparisons(n,s))
  opt <- spec$tool
  extra <- NULL
  if(!is.null(opt)) {
    if(!is.null(opt$share)) opt$share <- unlist(opt$share,use.names=FALSE)
    if(!is.null(opt$y)) opt$y <- unlist(opt$y,use.names=FALSE)
    extra <- list(options=opt,result=pc_run_tool(n,s,r,opt))
  }
  pc_write_results(out,n,s,r,extra)
}
writeLines(capture.output(sessionInfo()),file.path(out,"session.txt"))
message("Recalculated outputs written to rerun/. Original outputs remain in reference/.")
