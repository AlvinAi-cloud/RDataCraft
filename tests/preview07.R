app <- source("app.R")$value
checks <- 0L
check <- function(x,label) {
  if(!isTRUE(x)) stop("FAIL: ",label,call.=FALSE)
  checks <<- checks+1L;cat("PASS:",label,"\n")
}
fails <- function(x) inherits(try(x,silent=TRUE),"try-error")
near <- function(a,b,tol=1e-5) isTRUE(all.equal(as.numeric(a),as.numeric(b),tolerance=tol))
options(device=function(...) grDevices::pdf(file=NULL,...))
x <- c(0,10^seq(-2,2,length.out=25));y <- 8+92*x/(5+x)+sin(seq_along(x))*.5
tab <- pc_check_table(data.frame(x,A=y,B=y+sin(seq_along(y))))
n <- pc_normalize(tab,"xy")
s <- modifyList(pc_defaults(),list(layout="xy",graph="scatter",group1="A",group2="B",method="threepl",fit_scope="all"))
for(mode in c("independent","global")) {
  o <- modifyList(s,list(fit_mode=mode,fit_constraints='{"threepl":{"shared":["EC50"]}}'))
  fits <- lapply(c(1,1e-9),function(k) {
    source <- tab;source$x <- as.character(k*x)
    pc_analyze(pc_normalize(source,"xy"),"threepl",options=o)
  })
  r <- fits[[1]]
  ec <- function(z) as.matrix(z$parameters[z$parameters$parameter=="EC50",c("estimate","se","ci_low","ci_high")])
  check(all(is.finite(ec(fits[[2]]))) && near(ec(r),ec(fits[[2]])*1e9),paste(mode,"EC50, SE and limits are invariant to molar unit choice"))
  check(all(is.finite(r$curve$fit)) && min(r$curve$x)==0,paste(mode,"zero dose is in the fitted curve"))
  if(mode=="global") {
    m <- pc_summary_results_csv(r,n,o)
    check(near(m[2,2]+m[2,3],m[2,4]) && m[2,2]!=m[2,3],"per-series and joint SSE are distinct and additive")
    check(is.na(m[5,2]) && m[5,4]==nrow(n$data)-5,"joint df reported once")
    check(grepl("fitted jointly",as.character(pc_model_details_ui(r,n,o)),fixed=TRUE) && !any(grepl("Residual SD",pc_analysis_results_csv(r,n,o)[[1]],fixed=TRUE)),"global fit details and residual SD reflect the joint design")
  }
}
r <- pc_analyze(n,s$method,options=s)
equiv <- modifyList(s,list(method="fourpl",fit_constraints=pc_scale_fit_hill('{"fourpl":{"hill":{"fixed":1}}}',log(10))))
fixed <- pc_analyze(n,"fourpl",options=equiv)
check(near(fixed$curve$fit,r$curve$fit),"fixed Hill = +1 agrees with three-parameter prediction including control")
check(grepl("Fixed",as.character(pc_analysis_results_ui(fixed,n,equiv))) && any(pc_parameters_csv(fixed,n,equiv)$A=="Fixed"),"fixed coefficient status in result and CSV")
check(identical(pc_bound_hits(c(tiny=3e-12,edge=2),c(0,2),c(1,3)),"edge"),"only the active edge is flagged")
check(grepl("Zero dose",pc_plot(n,modifyList(s,list(log_x=TRUE)),r)$labels$caption),"log scale explains the omitted control")
steepX <- 10^seq(-1,1,length.out=41)
steep <- data.frame(x=steepX,A=8+92/(1+(1.5/steepX)^6)+sin(seq_along(steepX))*.12)
free <- pc_analyze(pc_normalize(steep,"xy"),"fourpl","A")
check(abs(pc_fit_coefficients(free,"A")["hill"]-6)<.05,"unrestricted 4PL recovers a steep Hill coefficient")
down <- pc_analyze(pc_normalize(data.frame(x,A=108-y),"xy"),"fourpl","A")
check(near(down$curve$fit[1],pc_fit_coefficients(down,"A")["top"]),"decreasing curve uses top at zero dose")
z <- pc_interpolate(n,s,r,"A",c(-1,mean(pc_fit_coefficients(r,"A")[1:2]),99.9))
check(is.na(z$table$concentration[1]) && near(z$table$concentration[2],pc_fit_coefficients(r,"A")["EC50"]) && z$table$status[3]=="Extrapolated","inverse calibration checks plateaus and extrapolation")
check(fails(pc_interpolate(n,s,r,"A",NaN)),"invalid unknown response rejected")
a <- pc_compare_models(n,s,"hill")$table
check(near(a$p,p.adjust(a$p_raw,"holm")) && all(a$numerator_df==1),"Hill comparison adjusts for all series")
check(fails(pc_compare_models(n,modifyList(s,list(fit_weight="inv_y2")),"hill")),"response-weighted nested comparison blocked")
local({
  x <- 0:15
  limits <- pc_normalize(data.frame(x,A=20+sqrt(x)+sin(seq_along(x))*.05),"xy")
  settings <- modifyList(s,list(method="fourpl",fit_scope="selected"))
  for(profile in c(FALSE,TRUE)) {
    settings$profile_ci <- profile
    fit <- pc_analyze(limits,"fourpl","A",options=settings)
    middle <- subset(fit$parameters,parameter=="logEC50")
    check(near(middle$estimate,log10(15000)) && middle$constraint=="At bound" &&
          all(is.na(middle[c("se","ci_low","ci_high")])) && sum(is.finite(fit$parameters$se))==3,
          paste("Numerical 4PL limit masks only the affected uncertainty, profile",profile))
  }
  check(grepl("active bounds",try(pc_compare_models(limits,settings,"hill"),silent=TRUE)),
        "Hill comparison refuses a midpoint on the numerical limit")
  check(grepl("active bounds",try(pc_bootstrap(limits,settings,fit,100L),silent=TRUE)),
        "bootstrap refuses a midpoint on the numerical limit")
  x <- seq(0,1,length.out=30)
  peak <- pc_normalize(data.frame(x,A=5+10*exp(-.5*(x-2.5)^2)+sin(seq_along(x))*.001),"xy")
  center <- subset(pc_analyze(peak,"gaussian","A")$parameters,parameter=="center")
  check(near(center$estimate,2) && center$constraint=="At bound" &&
          all(is.na(center[c("se","ci_low","ci_high","ci_method")])),"numerical Gaussian center limit is reported")
})
line <- modifyList(s,list(method="linear"))
nn <- pc_normalize(data.frame(X=1:20,A=1:20+sin(1:20),B=2*(1:20)+cos(1:20)),"xy")
reference <- anova(lm(value~x+group,nn$data),lm(value~x*group,nn$data))
comparison <- pc_compare_models(nn,line,"shared","slope")$table
check(near(comparison$F,reference$F[2]) && near(comparison$p,reference$'Pr(>F)'[2]),"shared slope test matches nested R linear models")
check(fails(pc_compare_models(nn,line,"shared","bad")),"unknown shared coefficients rejected")
set.seed(16)
long <- expand.grid(id=letters[1:12],x=1:4)
long$g <- rep(c("A","B"),each=6)
long$y <- long$x+rnorm(12)[as.integer(long$id)]+rnorm(48)
long$y[3] <- NA
design <- list(confirmed=TRUE,subject="id",treatment="g",time="x",response="y",kind="mixed")
mixed <- pc_longitudinal(pc_normalize(long,"multiple"),design)
ref <- nlme::lme(y~g*x,random=~1|id,data=transform(long,g=factor(g),id=factor(id)),na.action=na.omit)
check(near(mixed$table$estimate,nlme::fixef(ref)) && near(mixed$extra[[1]]$p[4],anova(ref,type="marginal")$'p-value'[4]),"unbalanced longitudinal estimates and interaction match nlme")
local({
  # Deliberately put the alphabetically last group first. The reported
  # contrasts must follow the table even if R has different contrast defaults.
  long$g <- ifelse(long$g=="A","Z","A")
  old <- options(contrasts=c("contr.sum","contr.poly"))
  on.exit(options(old))
  m <- pc_longitudinal(pc_normalize(long,"multiple"),design)
  check(identical(m$reference,"group Z at time 0") && near(m$table$estimate,mixed$table$estimate) &&
        near(m$extra[[1]]$p,mixed$extra[[1]]$p),"mixed model uses first observed treatment regardless of sort and contrast defaults")
  cm <- pc_longitudinal(pc_normalize(long,"multiple"),modifyList(design,list(categorical=TRUE)))
  check(identical(cm$reference,"group Z at time 1") && near(cm$table$estimate[1]+cm$table$estimate[2],mean(long$y[long$x==1 & long$g=="A"])),
        "categorical time uses first measured time and treatment contrasts")
})
check(fails(pc_longitudinal(pc_normalize(long,"multiple"),modifyList(design,list(confirmed=FALSE)))),"requires subject design confirmation")
check(fails(pc_longitudinal(pc_normalize(rbind(long,long[1,]),"multiple"),design)),"duplicate time within subject rejected")
wide <- data.frame(X=1:4,t(matrix(long$y,nrow=12)),check.names=FALSE)
names(wide) <- c("Time",paste0(rep(c("A","B"),each=6)," [rep ",1:6,"]"))
nw <- pc_normalize(wide,"xy")
check(near(pc_longitudinal(nw,design)$table$estimate,mixed$table$estimate),"long and wide repeated measures agree")
pair <- modifyList(line,list(xy_compare=TRUE,xy_compare_test="paired"))
p <- pc_xy_comparisons(nw,pair)
tt <- t.test(as.numeric(wide[1,2:7]),as.numeric(wide[1,8:13]),paired=TRUE)
check(near(p$table$p_raw[1],tt$p.value) && p$table$n1[1]==5 && p$table$unmatched_values[1]==1,"pairing preserves source replicate indices despite missing cells")
local({
  sparse <- wide
  sparse[1,2:7] <- NA
  ns <- pc_normalize(sparse,"xy")
  comparisons <- pc_xy_comparisons(ns,pair)
  fit <- pc_xy_attach_comparisons(pc_analyze(ns,"linear","A",options=pair),comparisons)
  check(grepl("3 of 4 planned X values",pc_methods_text(ns,pair,fit)) &&
    all(comparisons$table$family_size==4),"methods distinguish estimable X comparisons from the full correction family")
})
check(pc_decode_project(pc_project(wide,pair))$settings$xy_compare_test=="paired","paired comparison survives reopen")
rr <- pc_analyze(nw,"linear","A",options=pair)
ai <- pc_ai_context(wide,pair,"Simulated",TRUE)
check(!is.null(ai$data_check$analysis$xy_comparisons) && is.null(ai$data_check$analysis$curve) && is.null(ai$data_check$analysis$diagnostics),"AI receives pointwise comparisons without plot coordinates")
check(is.null(pc_ai_context(wide,pair,"Simulated",FALSE,list(value=rr))$data_check),"unchecked sharing excludes cached results")
many <- data.frame(x,replicate(20,y+rnorm(length(y),sd=.3)))
names(many) <- c("X",paste0("C",1:20))
context <- pc_ai_context(many,modifyList(s,list(method="fourpl",profile_ci=FALSE)),"Synthetic",TRUE)
bytes <- nchar(pc_ai_payload(list(context=context,prompt="Explain",history=list())),type="bytes")
check(bytes<120000L && length(context$data_check$analysis$dose_response)==20L,paste("20 curves fit the assistant request budget in",bytes,"bytes"))
check(near(jsonlite::fromJSON(pc_ai_payload(list(prompt="x",context=list(estimate=5.2e-12))))$context$estimate*1e12,5.2),"tiny numeric results retain precision in AI transport")
check(identical(pc_analysis_key(n,s),pc_analysis_key(n,modifyList(s,list(palette="earth",font_size=11)))),"style changes preserve analysis key")
check(!identical(pc_analysis_key(n,s),pc_analysis_key(n,modifyList(s,list(fit_scope="selected")))),"fit changes invalidate cache")
b <- pc_analyze(nn,"linear",options=line)
boot <- pc_bootstrap(nn,line,b,100L,123L)
check(identical(boot$table,pc_bootstrap(nn,line,b,100L,123L)$table) && all(boot$table$ci_high>boot$table$ci_low),"seeded bootstrap results repeat")
check(fails(pc_bootstrap(nn,line,b,1L,123L)),"undersized bootstrap rejected")
local({
  settings <- modifyList(line,list(fit_scope="selected",fit_constraints='{"linear":{"slope":{"upper":1}}}'))
  fit <- pc_analyze(nn,"linear","A",options=settings)
  check(!any(fit$parameters$constraint=="At bound") &&
          grepl("refit [0-9]+ reached a parameter bound",try(pc_bootstrap(nn,settings,fit,100L,123L),silent=TRUE)),
        "bootstrap detects bound hits during refitting without discarding tail draws")
  x <- 10^seq(-2,2,length.out=25)*1e-9
  nm <- pc_normalize(data.frame(x,A=8+92*x/(5e-9+x)+sin(seq_along(x))*.5),"xy")
  settings <- modifyList(s,list(fit_scope="selected",profile_ci=FALSE))
  fit <- pc_analyze(nm,"threepl","A",options=settings)
  ci <- pc_bootstrap(nm,settings,fit,100L,123L)$table
  check(ci$status[ci$parameter=="hill"]=="Fixed" && is.na(ci$ci_low[ci$parameter=="hill"]) &&
          ci$ci_low[ci$parameter=="EC50"]>0 && ci$ci_high[ci$parameter=="EC50"]<1e-8,
        "fixed Hill and nanomolar EC50 remain valid for bootstrap")
})
test <- data.frame(A=c(3,4,5,4,3,100),B=c(2,1,3,2,1,4))
review <- pc_outlier_review(pc_normalize(test),pc_defaults(),NULL)
check(sum(review$table$flagged)==1 && review$table$row[1]==6 && review$table$column[1]==1 && test$A[6]==100,"outlier screen retains source row and original values")
quoted <- pc_check_table(data.frame('X "units"'=1:2,label=c('A "sample"','B'),check.names=FALSE))
check(identical(pc_read_text(pc_table_text(quoted),"\t"),quoted),"quoted headers and values survive round trips")
check(grepl("mixed-effects model",pc_methods_text(nw,pair,rr,list(options=design,result=mixed)),fixed=TRUE),"Methods includes supplementary calculations")
scratch <- tempfile("preview-"); dir.create(scratch)
own <- file.path(scratch,paste0(Sys.getpid(),"-a.rdcraft"));other <- file.path(scratch,"9999999-b.rdcraft")
pc_recovery_write(pc_project(tab,s),own);pc_recovery_write(pc_project(tab,s),other)
canonical <- function(path) normalizePath(path,winslash="/",mustWork=TRUE)
candidates <- pc_recovery_list(own)
check(length(candidates)==1L && identical(canonical(candidates),canonical(other)),"recovery offers only the interrupted study, regardless of directory separators")
check(identical(pc_load_project(candidates[[1]])$table,tab),"the offered snapshot restores the full original table")
live_path <- file.path(scratch,paste0(Sys.getpid(),"-live.rdcraft"))
stopifnot(file.copy(own,live_path),file.copy(own,paste0(own,".prev")),file.copy(other,paste0(other,".prev")))
check(identical(canonical(pc_recovery_list(own)),canonical(other)),"exclude live sessions and duplicate backups")
stopifnot(file.rename(other,paste0(other,".test")))
check(identical(canonical(pc_recovery_list(own)),canonical(paste0(other,".prev"))),"an interrupted file rotation leaves the backup available")
stopifnot(file.rename(paste0(other,".test"),other))
if(.Platform$OS.type=="windows") {
  native <- normalizePath(own,winslash="\\",mustWork=TRUE)
  check(identical(canonical(pc_recovery_list(native)),canonical(other)),"Windows native paths identify the same recovery files")
}
check(fails(pc_recovery_write(list(format="bad"),other)) && identical(pc_load_project(other)$table,tab),"invalid autosave cannot destroy previous snapshot")
pc_repro_bundle(file.path(scratch,"x.zip"),wide,pair,pc_xy_attach_comparisons(rr,p),list(options=design,result=mixed))
unpack <- file.path(scratch,"unpack");unzip(file.path(scratch,"x.zip"),exdir=unpack)
check(all(file.exists(file.path(unpack,c("LICENSE","reproduce.R","input.tsv","versions.txt","reference/results.json","reference/figure.svg","reference/comparisons-by-X.csv")))),"standalone ZIP contains expected artifacts")
replay <- function(path,flags=character()) {
  args <- if(.Platform$OS.type=="windows") c("--vanilla","reproduce.R",flags) else c("--vanilla","--slave","--file=reproduce.R","--args",flags)
  processx::run(pc_r_engine(),args,wd=path,timeout=90000,env=c("current",R_LIBS_USER=paste(.libPaths(),collapse=.Platform$path.sep)))
}
replay(unpack)
check(near(read.csv(file.path(unpack,"rerun","comparisons-by-X.csv"))$p,p$table$p),"standalone replay regenerates per-X comparisons")
check(near(read.csv(file.path(unpack,"rerun","supplementary.csv"))$estimate,mixed$table$estimate),"standalone replay regenerates mixed model")
custom <- pc_r_record("Custom","result <- list(tables=list(table=head(data)))","",tab,"Input")
pc_repro_bundle(file.path(scratch,"r.zip"),advanced=custom)
custom_path <- file.path(scratch,"advanced");unzip(file.path(scratch,"r.zip"),exdir=custom_path)
check(fails(replay(custom_path)),"exported Advanced R code needs explicit review")
replay(custom_path,"--reviewed")
check(near(read.csv(file.path(custom_path,"rerun","table-1.csv"))$A,head(y)),"reviewed custom R replay has original observations")
unlink(scratch,recursive=TRUE)
cat(checks,"scientific preview checks passed\n")
