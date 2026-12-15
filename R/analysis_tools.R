# All calculations in this file run locally. They are also the engine used by
# exported scripts. Never interpolate table labels or model settings into code.
pc_fit_groups <- function(n,s) if(identical(s$fit_scope,"all")) n$groups else s$group1

pc_fit_coefficients <- function(r,g,field="estimate") {
  p <- pc_report_parameters(r$parameters)
  if("series" %in% names(p)) p <- p[p$series==g,,drop=FALSE]
  if(!nrow(p)) stop(paste("No fitted coefficients for",g))
  v <- setNames(p[[field]],p$parameter)
  if("logEC50" %in% names(v)) {
    v["EC50"] <- 10^v[["logEC50"]]
    if(field=="estimate") v["top"] <- v[["bottom"]] + exp(v[["logSpan"]])
    v <- v[intersect(c("bottom","top","EC50","hill"),names(v))]
  }
  v
}

pc_review_analysis <- function(n,s,r) {
  flags <- character()
  add <- function(...) flags <<- c(flags,paste0(...))
  if(is.null(r)) return("No current result. Resolve analysis errors before interpretation.")
  if(n$layout=="xy" && s$method %in% c("threepl","fourpl")) {
    for(g in pc_fit_groups(n,s)) {
      p <- tryCatch(pc_fit_coefficients(r,g),error=function(e) NULL)
      if(!length(p)) {add(g,": no fit. Check the series fit status.");next}
      x <- n$data$x[n$data$group==g]
      if(p["EC50"]<min(x) || p["EC50"]>max(x)) add(g,": EC50 is outside the measured range. Treat it as extrapolation.")
      f <- range(pc_dose_fraction(x,p["hill"]*log(10),log10(p["EC50"])))
      if(f[1]>.1 || f[2]<.9) add(g,": limited coverage of the ",paste(c("lower","upper")[c(f[1]>.1,f[2]<.9)],collapse=" and ")," plateau (fitted response does not reach the 10% or 90% region).")
      state <- r$parameters
      if("series" %in% names(state)) state <- state[state$series==g,,drop=FALSE]
      if(!any(state$parameter=="EC50" & state$constraint=="Fixed",na.rm=TRUE)) {
        ci <- vapply(c("ci_low","ci_high"),function(k) pc_fit_coefficients(r,g,k)[["EC50"]],numeric(1))
        if(!all(is.finite(ci)) || ci[1]<=0 || ci[2]/ci[1]>10)
          add(g,": EC50 is poorly determined. The interval is incomplete, crosses zero or spans more than tenfold.")
      }
    }
  }
  if(any(r$parameters$constraint=="At bound",na.rm=TRUE)) add("A parameter reached a fitting limit. Check the data range, model choice and any bounds you set.")
  if(n$layout=="xy" && (n$replicates>1L || anyDuplicated(n$x_values)>0))
    add("Are replicates independent biological units? Technical repeats do not increase biological n. Repeated time measurements may need a subject-level model.")
  if(n$layout=="column" && s$method %in% c("student","welch","mann","anova","welchanova","kruskal","multiple"))
    add("Confirm independent samples. If each row follows the same subject, consider a matched or repeated-measures analysis.")
  if(s$method %in% c("paired","signedrank","rm_anova","friedman") || (isTRUE(s$xy_compare) && identical(s$xy_compare_test,"paired")))
    add("Check that matching reflects subject identity, not the order in which values were entered.")
  if(s$method=="student") add("Check the equal-variance assumption. Welch's test allows unequal variances.")
  if(n$layout=="column" && length(n$groups)>2L && s$method %in% c("paired","student","welch","mann","signedrank"))
    add("This test covers only the two selected groups. Plan correction if testing additional pairs.")
  if(s$xy_compare && n$layout=="xy" && s$xy_compare_correction=="none") add("Pointwise P values are unadjusted. Review the family of X comparisons.")
  unique(flags)
}

pc_equation <- function(method) switch(method,
  threepl="Y = Bottom + (Top - Bottom) X / (EC50 + X), Hill n = +1",
  fourpl="Y = Bottom + (Top - Bottom) / (1 + (EC50 / X)^n), n = Hill coefficient",
  linear="Y = intercept + slope X",origin="Y = slope X",quadratic="Y = a + b X + c X^2",
  cubic="Y = a + b X + c X^2 + d X^3",logarithmic="Y = a + b ln(X)",
  power="Y = A X^b",exponential="Y = A exp(k X)",decay="Y = plateau + amplitude exp(-rate X)",
  association="Y = plateau - amplitude exp(-rate X)",michaelis="Y = Vmax X / (Km + X)",
  gaussian="Y = baseline + amplitude exp(-0.5 ((X - center) / sigma)^2)",NULL)

pc_rule_description <- function(rules,groups) {
  describe <- function(x) vapply(names(x),function(k) {
    a <- x[[k]]
    if(!length(a)) return(paste(k,"free"))
    if(!is.null(a$fixed)) return(paste(k,"fixed at",a$fixed))
    paste(k,paste(c(if(!is.null(a$lower)) paste("≥",a$lower),if(!is.null(a$upper)) paste("≤",a$upper)),collapse=" and "))
  },character(1))
  defaults <- describe(rules[setdiff(names(rules),c("groups","shared"))])
  c(if(length(defaults)) paste0("Default constraints were ",paste(defaults,collapse=", "),"."),
    unlist(lapply(intersect(groups,names(rules$groups)),function(g) {
      values <- describe(rules$groups[[g]])
      if(length(values)) paste0("For ",g,", the overrides were ",paste(values,collapse=", "),".")
    })))
}

pc_methods_text <- function(n,s,r,extra=NULL) {
  eq <- pc_equation(s$method)
  parts <- c(sprintf("Analyses were performed with RDataCraft v0.7.1 (R %s) using %s.",getRversion(),r$title))
  if(!is.null(eq)) {
    ok <- if(is.null(r$fit_status)) s$group1 else r$fit_status$series[r$fit_status$status=="Fitted"]
    shared <- pc_fit_constraints(s$fit_constraints)[[s$method]]$shared
    design <- if("Joint free parameters" %in% r$metrics$measure) paste("jointly with shared",paste(unlist(shared),collapse=", ")) else "independently"
    parts <- c(parts,sprintf("The model %s was fitted %s to %s by least squares on the original Y scale using %s and %s.",eq,design,paste(ok,collapse=", "),
      if(s$fit_replicates=="individual") "individual observations" else "mean responses at each X",
      switch(s$fit_weight,none="equal weights",inv_y2="inverse squared response weights",replicate_sd="inverse replicate variance weights")))
    if(s$method %in% c("threepl","fourpl") && any(n$data$x==0)) parts <- c(parts,"The model used its limiting response at zero concentration.")
    rules <- pc_fit_constraints(pc_scale_fit_hill(s$fit_constraints,1/log(10)))[[s$method]]
    if(length(rules)) parts <- c(parts,pc_rule_description(rules,ok))
    if(!is.null(r$parameters) && any(is.finite(r$parameters$ci_low) | is.finite(r$parameters$ci_high))) {
      ci <- if(any(r$parameters$ci_method=="Profile likelihood",na.rm=TRUE)) "profile likelihood with an extra sum-of-squares F threshold" else "a local t-based approximation"
      parts <- c(parts,paste0("Where estimable, 95% parameter intervals were obtained using ",ci,"."))
    }
  } else {
    if(s$method %in% c("welch","student","paired","mann","signedrank")) parts <- c(parts,paste0("The comparison used ",s$group1," and ",s$group2,"."))
    if(s$method %in% c("multiple","kruskal","simpleeffects")) parts <- c(parts,paste0("The multiplicity correction was ",s$correction,"."))
    if(s$method=="onesample") parts <- c(parts,paste0("The reference mean was ",s$null_mean,"."))
    if(s$method=="pca") parts <- c(parts,paste0("Variables were centered",if(s$pca_scale)" and scaled to unit SD" else "",". Variables included ",paste(r$pca$variables,collapse=", "),"."))
  }
  if(!is.null(r$xy_comparisons)) {
    t <- r$xy_comparisons
    adjustment <- switch(t$correction[1],holm="Holm adjustment",bonferroni="Bonferroni adjustment",none="unadjusted")
    parts <- c(parts,sprintf("Two-sided %s t tests comparing %s with %s using observed replicates were estimable at %d of %d planned X values (%s).",
      if(t$test[1]=="Paired") "paired" else "Welch",t$group1[1],t$group2[1],sum(is.finite(t$p_raw)),nrow(t),adjustment))
  }
  if(!is.null(extra)) {
    o <- extra$options
    parts <- c(parts,switch(o$kind,
      hill="Increasing three- and four-parameter models were refitted independently without user constraints and compared by extra sum-of-squares F tests with Holm adjustment across series.",
      shared=paste0("An extra sum-of-squares F test compared independent fits with a joint model sharing ",paste(o$share,collapse=", "),". Both models were refitted without other user constraints."),
      mixed=paste0("A linear mixed-effects model (nlme, REML) included treatment, ",if(isTRUE(o$categorical)) "categorical time" else "a linear time trend",", their interaction and a random intercept per subject. Incomplete observations were omitted. Marginal F tests assessed the fixed effects.",
        if(length(extra$result$reference)) paste0(" The reference was ",extra$result$reference,".")),
      inverse=paste0("Unknown concentrations were estimated by inverting the ",o$group," calibration curve. Predictions outside the observed X range were flagged as extrapolations."),
      outliers=paste(if(n$layout=="xy") "Fit residuals" else "Values","outside the quartiles by more than 1.5 interquartile ranges were flagged within series for review. No observations were automatically excluded."),
      bootstrap=sprintf("Pointwise 95%% percentile intervals were calculated by resampling centered residuals within each series at fixed X (%d successful refits of %d, seed %d).",extra$result$table$successful[1],o$draws,o$seed)))
  }
  paste(parts,collapse=" ")
}

pc_tool_result <- function(title,table,notes,extra=list()) list(title=title,table=table,notes=notes,extra=extra)
pc_extra_ss <- function(small,large,df1,df2) {
  if(!all(is.finite(c(small,large,df1,df2))) || df1<=0 || df2<=0 || large<=0 || small < large*(1-1e-7))
    stop("These fits do not support an extra sum-of-squares test. Check convergence, residual variation and degrees of freedom.")
  f <- max(0,small-large)/df1/(large/df2)
  data.frame(reduced_SSE=small,full_SSE=large,numerator_df=df1,residual_df=df2,F=f,p_raw=pf(f,df1,df2,lower.tail=FALSE))
}

pc_compare_models <- function(n,s,kind,share=NULL) {
  if(n$layout!="xy" || !length(pc_fit_parameters(s$method))) stop("Choose an XY regression first.")
  if(s$fit_weight!="none") stop("Use equal weights for this comparison. Estimated or response-dependent weights need separate validation.")
  s$profile_ci <- FALSE
  fits <- function(method,group=NULL) {
    z <- pc_analyze(n,method,group,options=s)
    if(any(z$fit_status$status!="Fitted") || any(z$parameters$constraint=="At bound",na.rm=TRUE))
      stop("All compared models must converge without active bounds.")
    z
  }
  if(kind=="hill") {
    if(!s$method %in% c("threepl","fourpl")) stop("Choose a dose-response model first.")
    groups <- pc_fit_groups(n,s)
    s$fit_mode <- "independent"; s$fit_scope <- "selected";s$fit_constraints <- "{}"
    rows <- lapply(groups,function(g) {
      a <- fits("threepl",g); b <- fits("fourpl",g)
      if(pc_fit_coefficients(b,g)["hill"]<=0) stop("Compare Hill = +1 only with an increasing 4PL fit.")
      if(!identical(a$diagnostics$x,b$diagnostics$x)) stop("The two models used different observations.")
      cbind(series=g,pc_extra_ss(sum(a$diagnostics$residual^2),sum(b$diagnostics$residual^2),1,b$n-4L))
    })
    t <- do.call(rbind,rows); t$p <- p.adjust(t$p_raw,"holm")
    title <- "Hill = 1 versus free Hill coefficient"
    note <- "New independent, increasing 3PL and 4PL fits with free plateaus and EC50. Other constraints are cleared for both fits. Holm correction across tested series."
  } else {
    if(length(n$groups)<2L) stop("Use at least two Y series.")
    if(!length(share) || any(!share %in% pc_fit_parameters(s$method))) stop("Choose at least one shared parameter.")
    s$fit_scope <- "all"
    s$fit_constraints <- as.character(jsonlite::toJSON(setNames(list(list(shared=as.list(share))),s$method),auto_unbox=TRUE))
    s$fit_mode <- "global"; a <- fits(s$method)
    s$fit_mode <- "independent"; b <- fits(s$method)
    if(!identical(a$diagnostics$x,b$diagnostics$x) || !identical(a$diagnostics$observed,b$diagnostics$observed)) stop("Different fit inputs.")
    t <- pc_extra_ss(sum(a$diagnostics$residual^2),sum(b$diagnostics$residual^2),
      length(share)*(length(n$groups)-1L),b$n-length(pc_fit_parameters(s$method))*length(n$groups))
    t$p <- t$p_raw
    title <- "Shared versus independent curves"
    note <- paste("New fits to all series. Only the reduced model shares",paste(share,collapse=", "),". Other user constraints are cleared in both fits.")
  }
  pc_tool_result(title,t,c(note,"Extra sum-of-squares F test. Both models use the same data and equal weights. Requires independent, approximately normal errors with common variance. Nonlinear F tests are approximate. A small P favors the full model."))
}

pc_interpolate <- function(n,s,r,group,y) {
  if(!s$method %in% c("threepl","fourpl") || !group %in% pc_fit_groups(n,s)) stop("Choose a fitted dose-response series.")
  if(!is.numeric(y) || !length(y) || length(y)>5000 || any(!is.finite(y))) stop("Enter 1–5,000 finite responses separated by spaces, commas or new lines.")
  p <- pc_fit_coefficients(r,group)
  if(!is.finite(p["hill"]) || p["hill"]==0 || p["top"]<=p["bottom"]) stop("This curve cannot be inverted.")
  frac <- (y-p["bottom"])/(p["top"]-p["bottom"])
  ok <- frac>0 & frac<1
  estimate <- rep(NA_real_,length(y))
  estimate[ok] <- exp(log(p["EC50"])+qlogis(frac[ok])/p["hill"])
  x <- n$data$x[n$data$group==group]; span <- range(x)
  ok <- ok & is.finite(estimate) & estimate>0
  estimate[!ok] <- NA_real_
  status <- ifelse(!ok,"Unavailable • at or beyond plateau or numeric range",
    ifelse(estimate<span[1] | estimate>span[2],"Extrapolated","Interpolated"))
  pc_tool_result("Estimate unknown concentrations",data.frame(series=group,response=y,concentration=estimate,status=status),
    c("Inverse prediction on the original X scale. Point estimates only. No dilution adjustment.",
      paste("Observed X range",paste(signif(span,6),collapse=" to "))))
}

pc_longitudinal <- function(n,opt) {
  if(!isTRUE(opt$confirmed)) stop("Confirm the subject structure before fitting.")
  if(n$layout=="xy") {
    if(n$replicates<2L || anyDuplicated(na.omit(n$x_values))) stop("Use one row per time and at least two distinct subject subcolumns per series.")
    d <- n$data
    frame <- data.frame(response=d$value,subject=interaction(d$group,d$replicate,drop=TRUE),treatment=d$group,time=d$x)
    missing <- n$missing
  } else if(n$layout=="multiple") {
    fields <- c(opt$subject,opt$treatment,opt$time,opt$response)
    if(length(fields)!=4L || anyDuplicated(fields) || !all(fields %in% names(n$table))) stop("Select four distinct columns for subject, group, time and response.")
    frame <- n$table[fields]; names(frame) <- c("subject","treatment","time","response")
    for(k in c("subject","treatment")) {
      frame[[k]] <- trimws(as.character(frame[[k]]))
      frame[[k]][frame[[k]]==""] <- NA
    }
    frame$response <- pc_numeric(frame$response,"Response")
    frame$time <- pc_numeric(frame$time,"Time")
    missing <- sum(!complete.cases(frame))
    frame <- frame[complete.cases(frame),,drop=FALSE]
  } else stop("Use XY subject subcolumns or a Multiple variables table.")
  # Use source order so replaying under a different collation locale cannot
  # change the reference treatment or its conditional time test.
  by_appearance <- function(x) factor(as.character(x),levels=unique(as.character(x)))
  frame$treatment <- by_appearance(frame$treatment)
  frame$subject <- by_appearance(frame$subject)
  if(anyDuplicated(frame[c("subject","time")])) stop("Each subject must have at most one response at each time.")
  if(any(tapply(as.character(frame$treatment),frame$subject,function(v) length(unique(v)))!=1L))
    stop("Use unique subject IDs across treatment groups. This model is for between-subject treatments.")
  repeated <- table(frame$subject)>=2
  people <- unique(frame[c("subject","treatment")])
  if(nlevels(frame$treatment)<2L || any(table(people$treatment[repeated[as.character(people$subject)]])<2L)) stop("Use two or more groups with two or more repeatedly measured subjects per group.")
  if(isTRUE(opt$categorical)) frame$time <- factor(frame$time)
  if(length(unique(frame$time))<2L || nlevels(frame$treatment)*length(unique(frame$time))>500L && is.factor(frame$time))
    stop("Check time values or choose a numeric time trend.")
  contrasts <- list(treatment="contr.treatment")
  if(is.factor(frame$time)) contrasts$time <- "contr.treatment"
  fit <- nlme::lme(response ~ treatment * time,random=~1|subject,data=frame,method="REML",na.action=na.fail,contrasts=contrasts)
  model <- summary(fit)$tTable
  t <- data.frame(term=rownames(model),estimate=model[,1],se=model[,2],df=model[,3],
    ci_low=model[,1]-qt(.975,model[,3])*model[,2],ci_high=model[,1]+qt(.975,model[,3])*model[,2],
    t=model[,4],p=model[,5],row.names=NULL)
  a <- anova(fit,type="marginal")
  omnibus <- data.frame(term=rownames(a),num_df=a$numDF,den_df=a$denDF,F=a[["F-value"]],p=a[["p-value"]])
  if(any(!is.finite(t$p)) || any(!is.finite(omnibus$p)))stop("Insufficient independent observations for these tests.")
  vc <- nlme::VarCorr(fit)
  reference <- paste("group",levels(frame$treatment)[1],"at time",if(is.factor(frame$time))levels(frame$time)[1] else "0")
  result <- pc_tool_result("Longitudinal mixed-effects model",t,c(
    paste(nrow(frame),"observations from",nrow(people),"subjects.",missing,"missing cells or incomplete rows omitted."),
    paste("REML random-intercept model for each subject. Fixed effects include treatment,",if(is.factor(frame$time))"categorical time" else "a linear time trend","and their interaction."),
    paste("Reference",reference,"• subject SD",signif(as.numeric(vc[1,"StdDev"]),5),"• residual SD",signif(as.numeric(vc[2,"StdDev"]),5)),
    "The treatment × time F test assesses whether trajectories differ. Main effects are conditional on the reference categories. Intervals are pointwise 95% t intervals. Assume independent subjects, Gaussian intercepts and residuals, constant error variance and missingness at random."),
    list("Marginal fixed-effect tests"=omnibus))
  result$reference <- reference
  result
}

pc_outlier_review <- function(n,s,r) {
  if(!n$layout %in% c("column","xy")) stop("Use column data or fitted XY series.")
  if(n$layout=="xy" && (!length(pc_fit_parameters(s$method)) || s$fit_replicates!="individual"))
    stop("Choose an XY model fitted to individual observations.")
  groups <- if(n$layout=="xy") pc_fit_groups(n,s) else n$groups
  out <- lapply(groups,function(g) {
    d <- n$data[n$data$group==g,,drop=FALSE]
    if(nrow(d)<4L) return(NULL)
    v <- d$value
    if(n$layout=="xy") {
      z <- r$diagnostics
      if("series" %in% names(z)) z <- z[z$series==g,,drop=FALSE]
      if(is.null(z) || nrow(z)!=nrow(d) || !isTRUE(all.equal(z$observed,v,check.attributes=FALSE))) stop("Fit each selected series to individual responses first.")
      v <- z$residual
    }
    q <- quantile(v,c(.25,.75),names=FALSE);spread <- diff(q)
    low <- q[1]-1.5*spread; high <- q[2]+1.5*spread
    flagged <- v<low | v>high
    column <- if(n$layout=="xy") 1L+(match(g,n$groups)-1L)*n$replicates+d$replicate else match(g,n$groups)
    data.frame(series=g,row=d$row_id,column=column,x=d$x,value=d$value,screened=v,lower=low,upper=high,flagged=flagged)
  })
  tab <- do.call(rbind,out)
  if(!nrow(as.data.frame(tab))) stop("At least four observations in a series are needed.")
  tab <- tab[order(!tab$flagged,tab$series,tab$row),,drop=FALSE]
  pc_tool_result("Review unusual observations",tab,c(
    paste(sum(tab$flagged),"flagged among",nrow(tab),"observations. Nothing has been removed."),
    paste("Tukey 1.5 × IQR fences for",if(n$layout=="xy")"unstandardized fit residuals" else "raw values","within each series with at least four observations."),
    "Screening only. Check the original record, model assumptions and experimental context. Exclude only with independent justification."))
}

pc_bootstrap <- function(n,s,r,B=500L,seed=1729L,progress=function(...) NULL) {
  if(n$layout!="xy" || !length(pc_fit_parameters(s$method)) || s$fit_weight!="none" || s$fit_replicates!="individual")
    stop("Residual bootstrap requires an XY regression fitted to individual observations with equal weights.")
  if(length(B)!=1L || !is.finite(B) || B<100L || B>5000L || B!=floor(B) ||
    length(seed)!=1L || !is.finite(seed) || seed!=floor(seed) || seed<0 || seed>.Machine$integer.max)
    stop("Use 100–5,000 draws and a nonnegative integer seed.")
  if(any(r$fit_status$status!="Fitted") || any(r$parameters$constraint=="At bound",na.rm=TRUE))
    stop("All requested curves must fit without active bounds.")
  groups <- pc_fit_groups(n,s)
  parts <- lapply(groups,function(g) {
    z <- r$diagnostics
    if("series" %in% names(z)) z <- z[z$series==g,,drop=FALSE]
    ix <- which(n$data$group==g)
    if(length(ix)!=nrow(z) || !isTRUE(all.equal(z$observed,n$data$value[ix],check.attributes=FALSE))) stop("Fit inputs have changed.")
    list(ix=ix,fit=z$fitted,residual=z$residual-mean(z$residual))
  })
  estimates <- function(a) {
    if(any(a$fit_status$status!="Fitted")) stop("Incomplete fit.")
    do.call(rbind,lapply(groups,function(g) {
      v <- pc_fit_coefficients(a,g)
      data.frame(series=g,parameter=names(v),estimate=as.numeric(v))
    }))
  }
  t <- estimates(r)
  fixed <- vapply(seq_len(nrow(t)),function(i) {
    p <- r$parameters
    if("series" %in% names(p)) p <- p[p$series==t$series[i],,drop=FALSE]
    isTRUE(p$constraint[match(t$parameter[i],p$parameter)]=="Fixed")
  },logical(1))
  if(all(fixed)) stop("No parameters are free.")
  s$profile_ci <- FALSE
  before <- get0(".Random.seed",envir=.GlobalEnv,inherits=FALSE)
  on.exit(if(is.null(before)) rm(".Random.seed",envir=.GlobalEnv) else assign(".Random.seed",before,envir=.GlobalEnv),add=TRUE)
  set.seed(seed)
  values <- matrix(NA_real_,B,nrow(t))
  for(i in seq_len(B)) {
    k <- n
    for(a in parts) k$data$value[a$ix] <- a$fit+sample(a$residual,replace=TRUE)
    refit <- tryCatch(suppressWarnings(pc_analyze(k,s$method,s$group1,s$group2,s)),error=function(e) NULL)
    # Dropping bound hits as failed draws would truncate the bootstrap tails.
    hits <- which(refit$parameters$constraint=="At bound")
    if(length(hits)) {
      parameter <- refit$parameters$parameter[hits]
      if("series" %in% names(refit$parameters)) parameter <- paste(refit$parameters$series[hits],parameter)
      stop(sprintf("Bootstrap refit %d reached a parameter bound (%s). Review the bounds and data range before estimating intervals.",
                   i,paste(unique(parameter),collapse=", ")))
    }
    v <- if(!is.null(refit)) tryCatch(estimates(refit),error=function(e) NULL)
    if(!is.null(v) && identical(t[1:2],v[1:2]) && all(is.finite(v$estimate))) values[i,] <- v$estimate
    if(i%%10L==0L) progress(paste("Bootstrap refits",i,"of",B))
  }
  ok <- complete.cases(values)
  if(sum(ok)<.9*B) stop(sprintf("Only %d of %d refits succeeded. Review fit stability before using bootstrap intervals.",sum(ok),B))
  t$ci_low <- t$ci_high <- NA_real_
  t[!fixed,c("ci_low","ci_high")] <- t(apply(values[ok,!fixed,drop=FALSE],2,quantile,c(.025,.975),names=FALSE))
  t$status <- ifelse(fixed,"Fixed","Bootstrap");t$successful <- sum(ok);t$draws <- B;t$seed <- seed
  pc_tool_result("Residual bootstrap • 95% intervals",t,c(
    sprintf("%d of %d complete refits. Seed %d. Percentile intervals use the 2.5th and 97.5th percentiles.",sum(ok),B,seed),
    "Centered residuals were resampled within series at fixed X. Each draw refits the same constraints and sharing scheme. Assumes independent, equal-variance errors. Unsuitable for repeated subject measurements.",
    if(any(!ok)) "Incomplete refits were omitted. Check sensitivity to fitting failures."))
}

pc_run_tool <- function(n,s,r,opt,progress=function(...) NULL) {
  switch(opt$kind,
    hill=pc_compare_models(n,s,"hill"), shared=pc_compare_models(n,s,"shared",opt$share),
    bootstrap=pc_bootstrap(n,s,r,opt$draws,opt$seed,progress),
    outliers=pc_outlier_review(n,s,r),mixed=pc_longitudinal(n,opt),
    inverse=pc_interpolate(n,s,r,opt$group,opt$y),
    stop("Choose an analysis tool."))
}
