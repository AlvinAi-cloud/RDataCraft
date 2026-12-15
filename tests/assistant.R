app<-source('app.R')$value
checks<-0L
check<-function(ok,label) {if(!isTRUE(ok)) stop('FAIL: ',label,call.=FALSE);checks<<-checks+1L;cat('PASS:',label,'\n')}
fails<-function(expr) inherits(tryCatch(force(expr),error=identity),'error')
op<-function(type,title,...) list(type=type,title=title,parameters=lapply(names(list(...)),function(key) list(key=key,value=as.character(list(...)[[key]]))))
plan<-function(...) list(answer='Synthetic test proposal',operations=list(...))
s<-pc_defaults();tab<-pc_example('column')$table;original<-tab
context<-pc_ai_context(tab,s,'Synthetic',FALSE)
check(is.null(context$data_tsv) && is.null(context$data_check),'unshared context excludes observations and computed results')
check(grepl('for="assistant_prompt"',as.character(pc_assistant_ui()),fixed=TRUE),'the assistant composer has an associated accessible label')
check(!is.null(pc_ai_context(tab,s,'Synthetic',TRUE)$data_check),'shared context includes real R results')
check(all(c('graphs','analyses','settings','columns') %in% names(context)),'context includes only supported graph and analysis catalogues')
r<-pc_ai_prepare(tab,s,'Synthetic',pc_ai_local_plan('polish',s))
check(identical(tab,original) && identical(r$table,original),'formatting preview preserves source observations')
check(r$settings$font_size==11 && r$settings$palette=='accessible' && !r$settings$show_p,'local formatting uses validated graph settings')
check(grepl('<svg',r$preview,fixed=TRUE),'graph preview is rendered before application')
r<-pc_ai_prepare(tab,s,'Synthetic',pc_ai_local_plan('summary',s))
check(r$reports[[1]]$result$method=='descriptive','analysis reports come from the R analysis engine')
r<-pc_ai_prepare(tab,s,'Synthetic',plan(op('analysis','Welch test',method='welch')))
expected<-pc_analyze(pc_normalize(tab,'column'),'welch',s$group1,s$group2,s)
check(isTRUE(all.equal(r$reports[[1]]$result$p,expected$p)),'assistant does not replace computed P values with generated numbers')
check(fails(pc_ai_prepare(tab,s,'Synthetic',plan(op('graph','Bad graph',graph='unsupported')))),'unsupported graphs reject atomically')
check(fails(pc_ai_prepare(tab,s,'Synthetic',plan(op('analysis','Wrong analysis',method='logrank')))),'analysis must match the table contract')
check(fails(pc_ai_prepare(tab,s,'Synthetic',plan(op('shell','Injected code',command='system(1)')))),'code execution is not an assistant operation')
check(fails(pc_ai_prepare(tab,s,'Synthetic',plan(op('graph','Unknown option',system='anything')))),'unknown settings reject')
check(fails(pc_ai_prepare(tab,s,'Synthetic',plan(op('graph','Bad numeric',font_size='NaN')))),'nonfinite numeric settings reject')
check(fails(pc_ai_prepare(tab,s,'Synthetic',plan(op('graph','Bad logical',show_p='yes')))),'logical settings require exact true/false values')
check(fails(pc_ai_prepare(tab,s,'Synthetic',plan(op('graph','Too large',x_axis_length='350')))),'axis fit validation also protects assistant previews')
r<-pc_ai_prepare(tab,s,'Synthetic',plan(op('rename_columns','Rename',Control='Vehicle')))
check(names(r$table)[1]=='Vehicle' && r$settings$group1=='Vehicle' && names(tab)[1]=='Control','renaming updates copied group references without changing source')
check(fails(pc_ai_prepare(tab,s,'Synthetic',plan(op('rename_columns','Duplicate',Control='Treatment A')))),'duplicate column names reject')
r<-pc_ai_prepare(tab,s,'Synthetic',plan(op('transform','Log10',operation='log10')))
check(isTRUE(all.equal(as.numeric(r$table[[1]]),log10(as.numeric(tab[[1]])))),'transform runs locally on a copy')
check(identical(tab,original),'data transforms leave the original table intact')
check(fails(pc_ai_prepare(tab,s,'Synthetic',plan(op('transform','Unsupported transform',operation='eval')))),'arbitrary transforms reject')
sx<-s;sx$layout<-'xy';sx$method<-'descriptive';sx$graph<-'xymean';sx$show_p<-FALSE
xy<-pc_xy_replicates(data.frame(X=0:4,Control=1:5),3);xy[[3]]<-as.character(2:6);xy[[4]]<-as.character(3:7)
r<-pc_ai_prepare(xy,sx,'Time course',pc_ai_local_plan('band',sx))
check(length(r$views)==2 && r$views$V1$settings$error=='sd' && r$views$V2$settings$error=='sem','time-course template produces separate SD and SEM graph views')
check(length(r$layout$selected)==2 && grepl('SD and SEM',r$preview,fixed=TRUE),'two-panel layout is rendered before application')
check(fails(pc_ai_prepare(tab,s,'Synthetic',pc_ai_local_plan('band',sx))),'time-course operations cannot bypass the table contract')
check(fails(pc_ai_local_plan('band',s)),'local band shortcut explains the XY requirement')
check(fails(pc_ai_prepare(tab,s,'Synthetic',plan(op('layout','Invalid layout',columns='4')))),'layout geometry is validated')
r<-pc_ai_prepare(tab,s,'Synthetic',list(answer='<script>untrusted()</script>',operations=list()))
check(is.null(r$table) && !length(r$operations),'answer-only responses do not create or mutate a table')
check(fails(pc_ai_prepare(tab,s,'Synthetic',list(answer='Invalid',operations=rep(plan(op('graph','x',graph='box'))$operations,7)))),'operation count is bounded')
# Isolate operation staging from account state; the native bridge has its own tests.
real_connected_ai<-pc_connected_ai
ai_commands<-list();ai_requests<-list();fake_account<-NULL
revision<-0L;connecting<-FALSE
pc_connected_ai<-function(deliver,connection_event) {
 ai_change<<-function(value=list(status="Synthetic connection")) {
   revision<<-revision+1L
   connection_event(value)
 }
 list(start=function(body) {ai_requests[[length(ai_requests)+1L]]<<-body;invisible(NULL)},
      cancel=function(...) invisible(NULL),close=function() invisible(NULL),status=function() 'Synthetic connection',
      command=function(action,body=list()) {ai_commands[[length(ai_commands)+1L]]<<-list(action=action,body=body);invisible(NULL)},
      account=function() fake_account,revision=function() revision,changing=function() connecting)
}
shiny::testServer(app,{
 session$setInputs(ai_mode='api',ai_model='draft-provider-model');session$flushReact()
 check(!any(vapply(ai_commands,function(x)x$action=='set_model',logical(1))),'an API connection draft does not change the active model before Save and connect')
 fake_account<<-'synthetic-account'
 session$setInputs(ai_mode='chatgpt',ai_model='account-provided-model');session$flushReact()
 check(any(vapply(ai_commands,function(x)x$action=='set_model' && identical(x$body$model,'account-provided-model'),logical(1))),'the ChatGPT model picker updates the selected account connection')
 fake_account<<-NULL
  # Explicit fixture: production startup is intentionally empty.
  raw(pc_example("column")$table);sheet_name("Treatment groups");project_name("Example study");document_open(TRUE)
 do.call(session$setInputs,pc_defaults());session$flushReact()
 before<-workbook()$D1;original_data<-raw()
 session$setInputs(assistant_local=list(kind='polish',nonce=1));session$flushReact()
 check(!is.null(assistant$ready()) && identical(workbook()$D1,before),'server stages a local preview without mutating workbook')
 session$setInputs(assistant_apply=1);session$flushReact()
 check(active_sheet()=='D2' && length(workbook())==2,'Apply creates a new table result')
 check(identical(workbook()$D1,before) && identical(raw(),original_data),'Apply preserves original source and linked settings')
 do.call(session$setInputs,views()[[active_view()]]$settings);session$flushReact()
 session$setInputs(assistant_local=list(kind='polish',nonce=2));session$flushReact()
 raw(within(raw(),Control<-rep('22',nrow(raw()))));session$flushReact()
 session$setInputs(assistant_apply=2);session$flushReact()
 check(length(workbook())==2,'stale preview cannot apply after source values change')
 session$setInputs(assistant_prompt='Explain this synthetic table',assistant_share=FALSE,assistant_send=1);session$flushReact()
 req<-assistant$pending()
 check(assistant$busy() && !is.null(req),'model request is staged asynchronously')
 session$setInputs(assistant_prompt='Second request',assistant_send=2);session$flushReact()
 check(identical(assistant$pending()$id,req$id) && assistant$busy(),'duplicate send preserves the running request')
 session$setInputs(assistant_response=list(id='stale-id',ok=TRUE,response='{}'));session$flushReact()
 check(assistant$busy(),'unrelated model responses are ignored')
 session$setInputs(assistant_response=list(id=req$id,ok=TRUE,response=jsonlite::toJSON(list(answer='Synthetic model answer',operations=list()),auto_unbox=TRUE)));session$flushReact()
 check(!assistant$busy() && is.null(assistant$ready()) && length(workbook())==2,'answer-only model response leaves workbook unchanged')
 check(!length(ai_requests[[1]]$history),'prior offline tool messages stay local')
 session$setInputs(assistant_submit=list(prompt='Interpret the shared results',share=TRUE,nonce=91));session$flushReact()
 shared_id <- assistant$pending()$id
 session$setInputs(assistant_response=list(id=shared_id,ok=TRUE,response=jsonlite::toJSON(list(answer='A private estimate',operations=list()),auto_unbox=TRUE)));session$flushReact()
 session$setInputs(assistant_submit=list(prompt='A stalled synthetic request',share=FALSE,nonce=99));session$flushReact();timed_id<-assistant$pending()$id
 prior <- tail(ai_requests,1)[[1]]$history
 check(identical(vapply(prior, function(m)m$text, character(1)),c("Explain this synthetic table","Synthetic model answer")),"turning off sharing retains unshared conversation and excludes shared results")
 session$setInputs(assistant_response=list(id=timed_id,ok=FALSE,message='The AI request timed out. No changes were applied.'));session$flushReact()
 check(!assistant$busy() && is.null(assistant$pending()) && is.null(assistant$ready()) && grepl('timed out',output$assistant_status),'a transport timeout clears the thinking state and displays the failure')
 session$setInputs(assistant_prompt='Style the graph',assistant_send=3);session$flushReact();id<-assistant$pending()$id
 check(assistant$busy() && !is.null(id),'a new request can start after a transport timeout')
 session$setInputs(assistant_stop=1);session$flushReact()
 session$setInputs(assistant_response=list(id=id,ok=TRUE,response=jsonlite::toJSON(pc_ai_local_plan('polish',settings()),auto_unbox=TRUE)));session$flushReact()
 check(!assistant$busy() && is.null(assistant$ready()),'stopped requests cannot apply a late model response')
 session$setInputs(assistant_clear=1);session$flushReact()
 check(!length(assistant$history()),'conversation can be cleared from the session')
 check(!'assistant_history' %in% names(snapshot()),'conversation history is excluded from saved studies')
 session$setInputs(assistant_submit=list(prompt='Current composer snapshot',share=FALSE,nonce=1));session$flushReact()
 check(tail(ai_requests,1)[[1]]$prompt=='Current composer snapshot' && is.null(tail(ai_requests,1)[[1]]$context$data_tsv),'atomic composer event uses current prompt and excludes values when unchecked')
 old_id<-assistant$pending()$id
 restore_project(pc_decode_project(pc_project(tab,s)),'Different study');session$flushReact()
 check(!assistant$busy() && is.null(assistant$pending()) && !length(assistant$history()) && is.null(assistant$ready()),'opening a new study cancels inference and removes prior conversation and operations')
 session$setInputs(assistant_response=list(id=old_id,ok=TRUE,response=jsonlite::toJSON(pc_ai_local_plan('polish',s),auto_unbox=TRUE)));session$flushReact()
 check(is.null(assistant$ready()) && !length(assistant$history()),'a late reply from the previous study cannot populate the new study')
 session$setInputs(assistant_local=list(kind='polish',nonce=10));session$flushReact()
 session$setInputs(assistant_discard=1);session$flushReact()
 check(is.null(assistant$ready()) && length(workbook())==1,'discarding a proposal leaves the source study intact')

})

# Control calculation changes directly so the test cannot race a worker process.
fixture<-function(input,output,session) {
  running<-shiny::reactiveVal(FALSE);version<-shiny::reactiveVal(1L)
  result<-shiny::reactiveVal(list(options=list(kind="outliers"),result=list(title="Synthetic review",table=data.frame(value=12))))
  a<-pc_assistant_server(input,output,session,
    capture=function() list(sheet="D1",view="V1",name="Test",table=tab,settings=s),
    calculated=function() list(value=expected),supplementary=result,
    supplementary_pending=running,supplementary_id=version,
    apply_result=function(x) stop("This test must not apply changes."))
}
shiny::testServer(fixture,{
  send<-function(text,share=TRUE) {
    session$setInputs(assistant_submit=list(prompt=text,share=share))
    session$flushReact()
  }
  answer<-function(id=a$pending()$id,proposal=list(answer="Synthetic response",operations=list())) {
    session$setInputs(assistant_response=list(id=id,ok=TRUE,response=jsonlite::toJSON(proposal,auto_unbox=TRUE)))
    session$flushReact()
  }
  last_request<-function() tail(ai_requests,1)[[1L]]
  count<-length(ai_requests)
  running(TRUE);send("Share results")
  check(length(ai_requests)==count && !a$busy() && grepl("supplementary analysis",output$assistant_status),"unfinished calculations cannot silently disappear from shared context")
  send(pc_ai_methods_prompt(),FALSE)
  check(length(ai_requests)==count && !a$busy(),"the Methods quick prompt waits for supplementary results")
  send("Which graph should I use?",FALSE)
  check(a$busy() && is.null(last_request()$context$data_check),"unshared questions remain available during a supplementary calculation")
  answer()
  running(FALSE);send("Report these values")
  check(identical(last_request()$context$data_check$analysis$supplementary,result()$result) &&
        grepl("interquartile",last_request()$context$data_check$methods),"the checked request includes current supplementary results and matching Methods")
  answer()
  send("Double check")
  check(length(last_request()$history)==2,"same source, sharing and connection preserve the matching conversation")
  old_id<-a$pending()$id
  version(2L);running(TRUE);session$flushReact()
  check(!a$busy() && is.null(a$pending()) && grepl("results changed",output$assistant_status),"a new calculation cancels the old shared request")
  answer(old_id,pc_ai_local_plan("polish",s))
  check(is.null(a$ready()),"no late operation is staged after a supplementary change")
  running(FALSE);result(NULL);send("Now the main fit only")
  check(!length(last_request()$history) && is.null(last_request()$context$data_check$analysis$supplementary),"clearing supplementary results excludes old estimates and messages")
  answer(proposal=pc_ai_local_plan("polish",s))
  check(!is.null(a$ready()),"a current shared reply stages an operation")
  version(3L);session$flushReact()
  check(is.null(a$ready()),"staged operations expire when their source calculation is replaced")
  send("Account one",FALSE)
  old_id<-a$pending()$id
  ai_change(list(chatgpt=list(activeId="second",accounts=list(list(id="second",label="Synthetic account")))))
  answer(old_id)
  check(!a$busy() && !length(a$history()) && is.null(a$ready()),"switching accounts clears history and excludes late replies")
  send("Account two",FALSE)
  check(!length(last_request()$history),"unshared history is isolated between accounts")
  answer()
  ai_change(list(model="other-model"))
  send("After model change",FALSE)
  check(!length(last_request()$history),"switching models does not forward previous messages")
  answer()
  connecting<<-TRUE
  count<-length(ai_requests)
  send("Do not transmit yet")
  check(length(ai_requests)==count && !a$busy() && grepl("connection is changing",output$assistant_status),"no study context is transmitted during an account switch")
  connecting<<-FALSE
})
pc_connected_ai<-real_connected_ai
cat(checks,'checks passed\n')
