pc_assistant_server <- function(input,output,session,capture,apply_result,open_r=NULL,calculated=NULL,calculate=function(n,s) pc_analyze(n,s$method,s$group1,s$group2,s),
                                supplementary=function() NULL,supplementary_pending=function() FALSE,supplementary_id=function() 0L) {
  connection_value<-shiny::reactiveVal(list())
  transport<-pc_connected_ai(function(message) session$sendCustomMessage('rdatacraft-ai-delivery',message),function(value) {shiny::isolate({
    sync_connection()
    connection_value(value)
    if(!is.null(value$chatgpt)) {
      accounts<-value$chatgpt$accounts
      choices<-if(length(accounts)) stats::setNames(vapply(accounts,function(x) x$id,character(1)),vapply(accounts,function(x) x$label,character(1))) else character()
      shiny::updateSelectInput(session,'ai_account',choices=choices,selected=value$chatgpt$activeId)
      if(!is.null(value$chatgpt$activeId) && !busy()) {
        shiny::updateRadioButtons(session,'ai_mode',selected='chatgpt')
        transport$command('account_models',list(registrationId=value$chatgpt$activeId))
      }
    }
    if(!is.null(value$connection)) {
      shiny::updateRadioButtons(session,'ai_mode',selected='api')
      shiny::updateSelectInput(session,'ai_provider',selected=value$connection$provider)
      shiny::updateTextInput(session,'ai_endpoint',value=value$connection$endpoint)
      shiny::updateTextInput(session,'ai_model',value=value$connection$model)
    }
    # $model would also match a discovery response containing only $models.
    model<-value[["model"]]
    if(is.character(model) && !identical(input$ai_model,model)) shiny::updateTextInput(session,'ai_model',value=model)
    if(!is.null(value$models)) {
      models<-value$models
      choices<-stats::setNames(vapply(models,function(x) if(is.null(x$id)) x$slug else x$id,character(1)),vapply(models,function(x) if(is.null(x$name)) x$display_name else x$name,character(1)))
      selected<-if(!is.null(input$ai_model) && input$ai_model %in% choices) input$ai_model else if(length(choices)) choices[1] else ''
      shiny::updateSelectInput(session,'ai_model_list',choices=choices,selected=selected)
    }
    session$sendCustomMessage('rdatacraft-ai-connection',c(value,list(loginBusy=FALSE)))
    if(!is.null(value$status) && !busy()) notify(if(startsWith(value$status,'Connected ·')) 'Ready. Ask about your analysis or describe a change.' else value$status)
    if(!is.null(value$error)) notify(value$error)
  })})
  pending<-shiny::reactiveVal(NULL); ready<-shiny::reactiveVal(NULL); history<-shiny::reactiveVal(list())
  busy<-shiny::reactiveVal(FALSE); status<-shiny::reactiveVal("Ask about your analysis or describe a change. Local tools work offline.")
  notify<-function(message) {status(message);session$sendCustomMessage("rdatacraft-ai-state",list(busy=busy(),message=message))}
  reset<-function(message='New study context. Describe what you want to do with this table.') {
    p<-pending()
    if(!is.null(p)) transport$cancel(p$id,announce=FALSE)
    pending(NULL);ready(NULL);history(list());busy(FALSE);notify(message)
    session$sendCustomMessage('rdatacraft-ai-reset',list())
  }
  # Neither the provider's credentials nor its account metadata belong in history.
  # The bridge increments this number even on same-endpoint API reconnections.
  connection_revision<-transport$revision()
  sync_connection<-function() {
    latest<-transport$revision()
    if(identical(connection_revision,latest)) return(FALSE)
    initial<-identical(connection_revision,0L) && !length(history()) && !busy() && is.null(ready())
    connection_revision<<-latest
    if(!initial) reset("The AI connection changed. A new conversation is ready.")
    !initial
  }
  fingerprint<-function(state) digest::digest(list(state$sheet,state$view,state$name,state$table,state$settings),algo="xxhash64")
  changed_results<-function(scope) {
    !is.null(scope$supplement) && (isTRUE(supplementary_pending()) || !identical(scope$supplement,supplementary_id()))
  }
  stale_message<-"Supplementary results changed. Send again to use the current results."
  shiny::observeEvent(supplementary_id(),{
    p<-pending()
    if(changed_results(p$scope)) {
      transport$cancel(p$id,announce=FALSE)
      pending(NULL);busy(FALSE);notify(stale_message)
    }
    if(changed_results(ready()$scope)) {ready(NULL);notify(stale_message)}
  },ignoreInit=TRUE)
  record<-function(role,text,scope=NULL) {
    h<-isolate(history())
    history(tail(c(h,list(list(role=role,text=substr(text,1,20000),scope=scope))),30))
  }
  show_plan<-function(state,plan,scope=NULL) {
    result<-pc_ai_prepare(state$table,state$settings,state$name,plan,calculate=calculate)
    ready(if(length(result$operations)) list(source=fingerprint(state),result=result,scope=scope) else NULL)
    record("assistant",result$answer,scope);notify(if(length(result$operations)) "Preview ready. Review the operations before applying to a new table copy." else "Response ready.")
  }
  fail<-function(e) {busy(FALSE);pending(NULL);ready(NULL);notify(conditionMessage(e))}
  shiny::observeEvent(input$assistant_connection,{
    shiny::showModal(pc_ai_connections_ui())
    tryCatch(transport$command('status'),error=function(e) notify(conditionMessage(e)))
  })
  shiny::observeEvent(input$assistant_status_check,{if(!busy()) notify(if(startsWith(transport$status(),'Connected ·')) 'Ready. Ask about your analysis or describe a change.' else transport$status());tryCatch(transport$command('status'),error=function(e) notify(conditionMessage(e)))})
  shiny::observeEvent(input$assistant_native_status,notify(pc_ai_text(input$assistant_native_status$message,1000)))
  send_request<-function(prompt,share) tryCatch({
    if(busy()) {notify("Finish or stop the current request first.");return()}
    if(isTRUE(transport$changing())) stop("The AI connection is changing. Wait for it to finish and send again.")
    if(sync_connection()) return()
    prompt<-trimws(pc_ai_text(prompt,6000));if(!nzchar(prompt)) stop("Enter a question or describe the change you want.")
    state<-capture();if(identical(state$open,FALSE)) stop('Create or open a study before asking about its data.')
    uses_results<-isTRUE(share) || identical(prompt,pc_ai_methods_prompt())
    if(uses_results && isTRUE(supplementary_pending())) stop("Wait for the supplementary analysis to finish before sharing results or drafting Methods.")
    current <- if(isTRUE(share) && !is.null(calculated)) calculated()
    if(isTRUE(current$pending)) stop("The fit is still running. Wait for it to finish before sharing results.")
    context<-pc_ai_context(state$table,state$settings,state$name,isTRUE(share),current,
                           supplement=if(isTRUE(share)) supplementary())
    # Keep local checks and any previously shared numbers out of unshared requests.
    scope <- list(sheet=state$sheet,view=state$view,shared=isTRUE(share),connection=connection_revision,
                  supplement=if(uses_results) supplementary_id(),source=if(isTRUE(share)) fingerprint(state))
    id<-paste0(as.integer(Sys.time()),"-",sample.int(1e8,1));pending(list(id=id,state=state,scope=scope,started=Sys.time()));ready(NULL);busy(TRUE)
    prior <- tail(Filter(function(m) identical(m$scope,scope),history()),10)
    prior <- lapply(prior,function(m) m[c("role","text")])
    record("user",prompt,scope);notify("Waiting for the selected model…")
    request<-list(id=id,instructions=pc_ai_instructions(),prompt=prompt,context=context,history=prior,schema=pc_ai_schema())
    transport$start(request)
  },error=fail)
  # Submit contains the current DOM text and sharing choice in one event.
  shiny::observeEvent(input$assistant_submit,send_request(input$assistant_submit$prompt,input$assistant_submit$share))
  shiny::observeEvent(input$assistant_send,send_request(input$assistant_prompt,isTRUE(input$assistant_share)))
  shiny::observeEvent(input$assistant_response,tryCatch({
    value<-input$assistant_response;request<-pending()
    if(is.null(request) || !identical(value$id,request$id)) return()
    busy(FALSE);pending(NULL)
    if(!isTRUE(value$ok)) stop(pc_ai_text(value$message,1500))
    if(sync_connection()) return()
    if(changed_results(request$scope)) stop(stale_message)
    text<-pc_ai_text(value$response,100000)
    plan<-jsonlite::fromJSON(text,simplifyVector=FALSE)
    if(!identical(fingerprint(request$state),fingerprint(capture()))) stop("The active table or graph changed during the request. Send again to use its current state.")
    show_plan(request$state,plan,request$scope)
  },error=fail))
  shiny::observeEvent(input$assistant_stop,{
    p<-pending();if(!is.null(p)) {transport$cancel(p$id,announce=FALSE)}
    pending(NULL);busy(FALSE);notify("Request stopped. No changes were applied.")
  })
  shiny::observeEvent(input$assistant_local,tryCatch({
    if(busy()) {notify("Stop the connected request before using a local tool.");return()}
    state<-capture();kind<-input$assistant_local$kind
    if(identical(kind,"check")) {
      n<-pc_normalize(state$table,state$settings$layout)
      counts<-table(n$data$group);missing<-sum(is.na(state$table) | trimws(as.matrix(state$table))=="")
      response<-paste0("Local data check: ",nrow(state$table)," rows, ",ncol(state$table)," columns; ",nrow(n$data)," usable observations. ",missing," blank cells. Observations by group: ",paste(names(counts),as.integer(counts),sep=" = ",collapse=", "),". ",pc_layout_help(state$settings$layout))
      show_plan(state,list(answer=response,operations=list()))
    } else show_plan(state,pc_ai_local_plan(kind,state$settings))
  },error=fail))
  shiny::observeEvent(input$assistant_apply,tryCatch({
    proposed<-ready();if(is.null(proposed)) stop("Preview an operation first.")
    if(!is.null(proposed$scope) && sync_connection()) return()
    if(changed_results(proposed$scope)) stop(stale_message)
    if(!identical(proposed$source,fingerprint(capture()))) stop("The source table or graph changed. Generate a fresh preview first.")
    if(!is.null(proposed$result$r_draft)) {
      if(is.null(open_r)) stop('Advanced R is unavailable in this session.')
      draft<-proposed$result$r_draft;source<-capture();draft$source<-list(table=source$table,name=source$name)
      open_r(draft);ready(NULL);notify('Draft opened in Advanced R. Review the script and choose Run reviewed script to execute it.');return()
    }
    apply_result(proposed$result);ready(NULL);notify("Applied to a new table copy. Save the study when you want to keep it.")
  },error=function(e) notify(conditionMessage(e))))
  shiny::observeEvent(input$assistant_discard,{ready(NULL);notify("Proposed operations discarded. No changes were applied.")})
  shiny::observeEvent(input$assistant_clear,{
    if(busy()) {notify("Stop the current request before clearing history.");return()}
    history(list());ready(NULL);notify("Conversation cleared from this session.")
  })
  output$assistant_history<-shiny::renderUI({
    h<-history();if(!length(h)) return(shiny::p(class="muted","Describe a graph, ask about your analysis, or arrange a figure. Use a local tool below to start without a model."))
    lapply(h,function(m) shiny::div(class=paste("assistant-message",m$role),shiny::strong(if(m$role=="user") "You" else "Assistant"),shiny::p(m$text)))
  })
  output$assistant_operations<-shiny::renderUI({
    p<-ready();if(is.null(p)) return(shiny::p(class="muted","Proposed graph changes and R drafts appear here for review. Nothing runs or changes automatically."))
    r<-p$result
    if(!is.null(r$r_draft)) return(shiny::tagList(shiny::p('R script draft only: it has not executed.'),shiny::tags$pre(r$r_draft$code),shiny::p(paste('Required packages:',r$r_draft$packages)),shiny::div(class='assistant-actions',shiny::actionButton('assistant_apply','Open in Advanced R',class='btn-primary'),shiny::actionButton('assistant_discard','Discard'))))
    shiny::tagList(shiny::p("Source observations stay in the original table. The preview creates a new table copy."),
      shiny::tags$ol(lapply(r$operations,function(op) shiny::tags$li(shiny::strong(op$title),shiny::tags$ul(lapply(op$parameters,function(v) shiny::tags$li(paste(v$key,"=",v$value))))))),
      lapply(r$reports,function(a) shiny::tags$details(shiny::tags$summary(a$title," · calculated by R"),shiny::tags$pre(jsonlite::toJSON(a$result,auto_unbox=TRUE,pretty=TRUE,na="null",digits=7)))),
      shiny::tags$img(class="assistant-preview",src=paste0("data:image/svg+xml;base64,",jsonlite::base64_enc(charToRaw(r$preview))),alt="Preview of proposed graph or figure layout"),
      shiny::div(class="assistant-actions",shiny::actionButton("assistant_apply","Apply to new table copy",class="btn-primary"),shiny::actionButton("assistant_discard","Discard")))
  })
  output$assistant_context<-shiny::renderText({s<-capture();paste(s$name,"·",nrow(s$table),"rows ·",s$settings$layout,"·",s$settings$graph)})
  output$assistant_connection_summary<-shiny::renderText({
    v<-connection_value()
    if(is.character(v$status) && startsWith(v$status,'Connected ·')) v$status else 'No provider connected · set up through AI → Accounts and Models…'
  })
  output$assistant_status<-shiny::renderText({
    if(!busy() || is.null(pending()$started)) return(status())
    shiny::invalidateLater(1000,session)
    elapsed <- max(0,floor(as.numeric(difftime(Sys.time(),pending()$started,units="secs"))))
    stage <- if(elapsed<3) "Sending request" else if(elapsed<45) "Waiting for the selected model" else "Still waiting for the provider. You can stop this request."
    paste(stage,"·",elapsed,"s")
  })
  for(id in c("assistant_history","assistant_operations","assistant_context","assistant_status","assistant_connection_summary")) shiny::outputOptions(output,id,suspendWhenHidden=FALSE)
  api_body<-function() list(connection=list(provider=input$ai_provider,endpoint=if(identical(input$ai_provider,'compatible')) input$ai_endpoint else '',apiKey=if(is.null(input$ai_key)) '' else input$ai_key))
  op<-function(action,body=list()) tryCatch({if(action=='sign_in') session$sendCustomMessage('rdatacraft-ai-connection',list(notice='Complete sign-in and consent in your browser, then return here.',loginBusy=TRUE));transport$command(action,body)},error=function(e) {notify(conditionMessage(e));session$sendCustomMessage('rdatacraft-ai-connection',list(error=conditionMessage(e),loginBusy=FALSE))})
  shiny::observeEvent(input$ai_sign_in,op('sign_in'))
  shiny::observeEvent(input$ai_cancel_login,op('cancel_login'))
  shiny::observeEvent(input$ai_activate,op('activate',list(registrationId=input$ai_account)))
  shiny::observeEvent(input$ai_reauthorize,op('sign_in',list(registrationId=input$ai_account)))
  shiny::observeEvent(input$ai_sign_out,op('sign_out',list(registrationId=input$ai_account)))
  shiny::observeEvent(list(input$ai_models,input$ai_discover),{
    if(is.null(input$ai_provider)) return()
    if(identical(input$ai_mode,'chatgpt') && !is.null(transport$account())) op('account_models',list(registrationId=transport$account()))
    else op('models',if(nzchar(if(is.null(input$ai_key)) '' else input$ai_key) || identical(input$ai_provider,'compatible')) api_body() else list())
  })
  shiny::observeEvent(input$ai_connect,{
    op('connect',c(api_body(),list(model=input$ai_model,remember=isTRUE(input$ai_remember))))
    shiny::updateTextInput(session,'ai_key',value='')
    session$sendCustomMessage('rdatacraft-ai-clear-key',list())
  })
  shiny::observeEvent(input$ai_model_list,{if(nzchar(input$ai_model_list)) shiny::updateTextInput(session,'ai_model',value=input$ai_model_list)})
  shiny::observeEvent(input$ai_model,{if(nzchar(input$ai_model) && identical(input$ai_mode,'chatgpt') && !is.null(transport$account())) op('set_model',list(model=input$ai_model))},ignoreInit=TRUE)
  shiny::observeEvent(input$ai_provider,{shiny::updateTextInput(session,'ai_key',value='');shiny::updateSelectInput(session,'ai_model_list',choices=character());transport$command('discard_models')},ignoreInit=TRUE)
  shiny::observeEvent(input$ai_test,op('test',list(model=input$ai_model)))
  shiny::observeEvent(input$ai_disconnect,op('disconnect'))
  shiny::observeEvent(input$ai_forget,op('forget'))
  shiny::observeEvent(input$ai_settings_closed,{shiny::updateTextInput(session,'ai_key',value='');op('cancel_login')})
  session$onSessionEnded(function() transport$close())
  compose<-function(prompt) {session$sendCustomMessage('rdatacraft-ai-compose',list(prompt=pc_ai_text(prompt,6000)));invisible(TRUE)}
  invisible(list(pending=pending,ready=ready,history=history,busy=busy,compose=compose,reset=reset))
}
