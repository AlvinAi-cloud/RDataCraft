pc_analysis_controls <- function() {
  div(class="card-surface analysis-lab",
    div(class="analysis-actions",
      conditionalPanel("['column','xy','multiple'].includes(input.layout)",actionButton("analysis_tools","More analyses…",class="btn-primary")),
      actionButton("review_analysis","Check analysis",title="Review assumptions and draft the methods"),
      downloadButton("export_repro","Export reproducible R analysis",class="btn-outline-secondary")),
    conditionalPanel("output.fit_running",div(class="fit-progress",role="status",textOutput("fit_stage",inline=TRUE),actionButton("stop_fit","Stop fit"))),
    conditionalPanel("output.fit_failed",actionButton("retry_fit","Retry fit")),
    conditionalPanel("output.tool_status",div(class="fit-progress",role="status",textOutput("tool_status",inline=TRUE),
      conditionalPanel("output.tool_running",actionButton("stop_tool","Stop calculation")))),
    uiOutput("tool_result"))
}

# Determine availability before opening a calculation. Keep the requirements
# visible so that an unavailable method can be discovered from other layouts.
pc_tool_menu <- function(n,s) {
  xy <- n$layout=="xy"
  model <- xy && length(pc_fit_parameters(s$method))>0
  choices <- c(
    if(xy && s$method %in% c("threepl","fourpl")) c("Compare Hill = 1 with a free Hill coefficient"="hill","Estimate unknown concentrations"="inverse"),
    if(model) c("Compare shared and independent fits"="shared","Bootstrap confidence intervals"="bootstrap"),
    if(n$layout %in% c("multiple","xy")) c("Longitudinal mixed-effects model"="mixed"),
    if(n$layout %in% c("column","xy")) c("Review possible outliers"="outliers"))
  reasons <- character()
  if(xy) {
    if(length(n$groups)<2L) reasons["shared"] <- "Shared fitting requires two or more Y series."
    if(model && s$fit_weight!="none") {
      reasons[c("shared","hill","bootstrap")] <- "Use equal weights for curve comparisons and bootstrap intervals."
    }
    if(!model || s$fit_replicates!="individual") {
      reasons["outliers"] <- "To screen residuals, fit a regression to individual observations."
      if(model) reasons["bootstrap"] <- "For bootstrap intervals, fit individual observations with equal weights."
    }
    if(n$replicates<2L || anyDuplicated(na.omit(n$x_values)) || length(n$groups)<2L)
      reasons["mixed"] <- "For a mixed model, use two or more groups, one row per time and at least two subject subcolumns per group."
  }
  list(choices=choices[!choices %in% names(reasons)],notes=unique(unname(reasons[names(reasons) %in% choices])))
}

pc_tools_server <- function(input,output,session,normalized,settings,analysis_state,graph_analysis,raw,add_sheet,sheet_name,active_sheet,active_view) {
  job <- pc_analysis_worker(session)
  request <- reactiveVal(NULL)
  id <- reactiveVal(0L)
  change_request <- function(x) {
    id(isolate(id()) + 1L)
    request(x)
  }
  reset <- function() {job$reset();change_request(NULL)}
  fingerprint <- reactive(digest::digest(list(active_sheet(),active_view(),pc_analysis_key(normalized(),settings())),algo="xxhash64"))
  valid <- reactive({
    z <- request()
    !is.null(z) && identical(z$key,fingerprint())
  })
  observe({if(!is.null(request()) && !valid()) reset()})
  pending <- reactive(valid() && isTRUE(job$current()$pending))
  observe({
    session$sendCustomMessage("rdatacraft-calculation",list(
      fitting=isTRUE(analysis_state()$pending),running=pending()))
  })
  current <- reactive({
    if(!valid()) return(NULL)
    ans <- job$current()
    if(!is.null(ans$value)) list(options=request()$options,result=ans$value)
  })
  fail <- function(e) showNotification(conditionMessage(e),type="error",duration=10)
  observeEvent(input$review_analysis,tryCatch({
    if(pending()) stop("Wait for the additional calculation before drafting the methods.")
    n <- normalized(); s <- settings(); r <- graph_analysis()
    if(is.null(analysis_state()$value)) stop(analysis_state()$error)
    notes <- pc_review_analysis(n,s,r)
    showModal(modalDialog(title="Check analysis",size="l",
      p("Local checks based on the active result. Experimental design still needs your review."),
      if(length(notes)) tags$ul(lapply(notes,tags$li)) else p("No specific flags. Confirm independence, sampling and the assumptions of the chosen method."),
      h4("Methods draft"),p(pc_methods_text(n,s,r,current())),
      p(class="muted","Confirm the design, exclusions and experimental units before using this text."),footer=modalButton("Close")))
  },error=fail))
  modal_key <- reactiveVal(NULL)
  observeEvent(input$analysis_tools,tryCatch({
    n <- normalized();s <- settings()
    modal_key(fingerprint())
    menu <- pc_tool_menu(n,s)
    if(isTRUE(job$current()$pending)) stop("Stop the running analysis first.")
    if(!length(menu$choices)) {
      showModal(modalDialog(title="More analyses",
        p("Change the table layout or analysis settings to use these tools."),
        tags$ul(lapply(menu$notes,tags$li)),footer=modalButton("Close")))
      return()
    }
    showModal(modalDialog(title="Analysis tools",size="m",
      selectInput("tool_kind","Calculation",menu$choices,selectize=FALSE,width="100%"),
      if(length(menu$notes)) tags$details(class="tool-requirements",tags$summary("Why are some tools unavailable?"),tags$ul(lapply(menu$notes,tags$li))),
      conditionalPanel("['shared','hill'].includes(input.tool_kind)",
        p("Compare new nested fits with an extra sum-of-squares F test. Uses equal weights and the current replicate setting. Both models omit user constraints. Your displayed fit stays unchanged."),
        conditionalPanel("input.tool_kind=='shared'",
          checkboxGroupInput("tool_share","Share these parameters across all Y series",pc_fit_parameters(s$method),
            selected=unlist(pc_fit_constraints(s$fit_constraints)[[s$method]]$shared))),
        conditionalPanel("input.tool_kind=='hill'",p("Compare increasing 3PL and 4PL models independently for the selected series. Holm correction across series."))),
      conditionalPanel("input.tool_kind=='bootstrap'",
        p("Refit centered residuals within each series for percentile 95% intervals. Use individual observations, equal weights and independent errors. If a refit reaches a bound, review the constraints before using bootstrap intervals."),
        numericInput("tool_draws","Refits",500,min=100,max=5000,step=100),
        numericInput("tool_seed","Random seed",1729,min=0,max=.Machine$integer.max,step=1)),
      conditionalPanel("input.tool_kind=='mixed'",
        if(n$layout=="xy") p("X is time. Each Y series is a treatment group. Each replicate subcolumn must follow a distinct subject across all rows. Repeat this same structure at every time point.") else
          div(p("Use one row per subject and time. Give each subject a unique ID across all groups."),
            lapply(seq_len(4),function(i) selectInput(paste0("tool_field",i),c("Subject ID","Treatment group","Time","Response")[i],names(raw()),selected=names(raw())[min(ncol(raw()),i)],selectize=FALSE,width="100%"))),
        selectInput("tool_time","Time effect",c("Linear trend"="linear","Separate effect for each time"="factor"),selectize=FALSE,width="100%"),
        p("Fit a subject random intercept, treatment, time and their interaction. Incomplete observations are omitted."),
        checkboxInput("tool_confirm","Each subject belongs to one group and can be tracked across time.",FALSE)),
      conditionalPanel("input.tool_kind=='outliers'",p("Flag observations beyond 1.5 × IQR from the quartiles within each group. For XY, screen residuals from fits to individual observations. Nothing is removed automatically.")),
      conditionalPanel("input.tool_kind=='inverse'",
        selectInput("tool_group","Calibration curve",pc_fit_groups(n,s),selectize=FALSE,width="100%"),
        textAreaInput("tool_y","Unknown responses (Y)",rows=5,width="100%",placeholder="One value per line or separated by commas")),
      footer=tagList(modalButton("Cancel"),actionButton("run_tool","Run analysis",class="btn-primary"))))
  },error=fail))
  observeEvent(input$run_tool,tryCatch({
    if(!identical(fingerprint(),modal_key())) stop("Table changed. Reopen Analysis tools.")
    if(pending()) stop("Wait for the current calculation or stop it first.")
    if(!input$tool_kind %in% pc_tool_menu(normalized(),settings())$choices)
      stop("This calculation does not apply to the current settings. Reopen Analysis tools.")
    opt <- switch(input$tool_kind,
      hill=list(kind="hill"),shared=list(kind="shared",share=input$tool_share),
      mixed=list(kind="mixed",subject=input$tool_field1,treatment=input$tool_field2,time=input$tool_field3,
        response=input$tool_field4,categorical=input$tool_time=="factor",confirmed=isTRUE(input$tool_confirm)),
      inverse=list(kind="inverse",group=input$tool_group,y=suppressWarnings(as.numeric(strsplit(trimws(input$tool_y),"[,;[:space:]]+")[[1]]))),
      outliers=list(kind="outliers"),bootstrap=list(kind="bootstrap",draws=input$tool_draws,seed=input$tool_seed),stop("Choose a tool."))
    if(opt$kind=="mixed" && !opt$confirmed) stop("Confirm the subject structure first.")
    if(opt$kind=="shared" && !length(opt$share)) stop("Select a parameter to share.")
    if(opt$kind=="inverse" && (!length(opt$y) || any(!is.finite(opt$y)))) stop("Enter numeric responses.")
    r <- if(opt$kind %in% c("bootstrap","inverse") || opt$kind=="outliers" && settings()$layout=="xy") {
      if(is.null(analysis_state()$value)) stop(analysis_state()$error)
      analysis_state()$value
    }
    if(opt$kind=="mixed" && normalized()$layout=="xy") opt[c("subject","treatment","time","response")] <- NULL
    change_request(list(key=fingerprint(),options=opt))
    job$start(paste0("tool-",id()),normalized(),settings(),r,opt)
    removeModal()
  },error=fail))
  observeEvent(input$stop_tool,job$cancel())
  observeEvent(input$dismiss_tool,reset())
  output$tool_running <- pending
  outputOptions(output,"tool_running",suspendWhenHidden=FALSE)
  output$tool_status <- renderText({
    if(!valid()) return("")
    if(isTRUE(job$current()$pending)) job$progress() else job$current()$error
  })
  outputOptions(output,"tool_status",suspendWhenHidden=FALSE)
  output$tool_result <- renderUI({
    z <- current(); if(is.null(z)) return(NULL)
    result <- z$result;tab <- result$table
    tagList(
      div(class="section-heading",h4(result$title),div(downloadButton("tool_csv","Results CSV"),
        if(length(result$extra)) downloadButton("tool_extra","Tests CSV"),actionButton("dismiss_tool","Dismiss"))),
      tags$ul(lapply(result$notes,tags$li)),
      lapply(names(result$extra),function(k) tagList(h5(k),pc_result_table_ui(result$extra[[k]],k))),
      if(nrow(tab)>150) p("Showing the first 150 rows. Results CSV includes all rows."),
      pc_result_table_ui(head(tab,150L),result$title),
      if(z$options$kind=="outliers" && any(tab$flagged)) {
        ix <- which(tab$flagged)
        div(selectizeInput("tool_exclude","Select flagged cells to omit from a new worksheet",multiple=TRUE,
          choices=setNames(ix,paste(tab$series[ix],"• row",tab$row[ix],"• column",tab$column[ix],"•",signif(tab$value[ix],6)))),
          checkboxInput("tool_reviewed","I reviewed these cells and have a reason for excluding them.",FALSE),
          actionButton("copy_reviewed","Create reviewed worksheet"))
      },
      p(class="muted","Supplementary results stay here until you change analysis or study. Export the ZIP to keep the settings and results."))
  })
  observeEvent(input$copy_reviewed,tryCatch({
    z <- current();tab <- z$result$table;ix <- as.integer(input$tool_exclude)
    if(!identical(z$options$kind,"outliers") || !isTRUE(input$tool_reviewed) || !length(ix) || !all(ix %in% which(tab$flagged)))
      stop("Select flagged cells and confirm review first.")
    copy <- raw()
    for(i in ix) copy[tab$row[i],tab$column[i]] <- NA_character_
    pc_normalize(copy,settings()$layout)
    add_sheet(copy,settings(),paste0(substr(sheet_name(),1,72)," • reviewed"))
  },error=fail))
  output$tool_csv <- downloadHandler("additional-analysis.csv",function(file) {
    req(current());write.csv(current()$result$table,file,row.names=FALSE,na="",fileEncoding="UTF-8")
  })
  output$tool_extra <- downloadHandler("fixed-effect-tests.csv",function(file) {
    req(current());write.csv(current()$result$extra[[1]],file,row.names=FALSE,na="",fileEncoding="UTF-8")
  })
  list(current=current,pending=pending,id=id,reset=reset)
}
