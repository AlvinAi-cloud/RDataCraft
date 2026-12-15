# Native hosts give each window a distinct file. Dirty snapshots are never
# written beside an original study, and recovered scripts are not evaluated.
pc_recovery_write <- function(project,path) {
  folder <- dirname(path)
  if(!dir.exists(folder)) dir.create(folder,recursive=TRUE,mode="0700",showWarnings=FALSE)
  if(!dir.exists(folder)) stop("The recovery directory is unavailable.")
  stage <- tempfile(".writing-",tmpdir=folder)
  on.exit(unlink(stage),add=TRUE)
  pc_write_project(project,stage)
  Sys.chmod(stage,"0600")
  # Verify a completed snapshot before replacing the last recoverable version.
  pc_load_project(stage)
  old <- paste0(path,".prev")
  if(.Platform$OS.type=="windows" && file.exists(path)) {
    if(file.exists(old)) unlink(old)
    if(!file.rename(path,old)) stop("Unable to rotate the last recovery file.")
  }
  if(!file.rename(stage,path)) stop("Unable to commit the recovery file.")
  if(file.exists(old)) unlink(old)
  invisible(path)
}

pc_recovery_list <- function(own) {
  # The Windows host and R can spell the same directory with different separators.
  # Compare names within this one directory before building paths for I/O.
  folder <- dirname(own)
  entries <- list.files(folder,pattern="^[0-9]+-[A-Za-z0-9-]+[.]rdcraft([.]prev)?$")
  mine <- basename(own)
  entries <- setdiff(entries,c(mine,paste0(mine,".prev")))
  entries <- entries[!endsWith(entries,".prev") | !sub("[.]prev$","",entries) %in% entries]
  files <- file.path(folder,entries)
  live <- vapply(files,function(file) {
    pid <- suppressWarnings(as.integer(sub("-.*","",basename(file))))
    if(is.na(pid) || pid<2L) return(TRUE)
    tryCatch(ps::ps_is_running(ps::ps_handle(pid)),error=function(e) FALSE)
  },logical(1))
  sizes <- file.size(files)
  files <- files[!live & !is.na(sizes) & sizes<=30e6]
  files[order(file.mtime(files),decreasing=TRUE)]
}

pc_recovery_server <- function(input,output,session,dirty,snapshot,opened,restore,saved,signature) {
  own <- Sys.getenv("RDATACRAFT_RECOVERY_FILE")
  if(!nzchar(own)) return(invisible(NULL))
  recovered <- reactiveVal(NULL)
  # debounce() still evaluates its input on every edit. Build and validate the
  # full project only after the user pauses, inside the error handler below.
  update <- debounce(reactive(list(signature=signature(),dirty=dirty())),1800)
  observeEvent(update(),{
    tryCatch({
      if(!isTRUE(dirty())) {unlink(c(own,paste0(own,".prev")));recovered(NULL);return()}
      pc_recovery_write(snapshot(),own)
      previous <- recovered()
      if(!is.null(previous)) {
        # A different project may have opened during the debounce interval.
        if(identical(saved(),"recovery-needs-save")) unlink(c(previous,paste0(previous,".prev")))
        recovered(NULL)
      }
      removeNotification("recovery-failed")
    },error=function(e) showNotification(paste("Recovery snapshot unavailable.",conditionMessage(e)),
      type="warning",id="recovery-failed",duration=12))
  })
  refresh <- reactiveVal(0L)
  candidates <- reactive({
    refresh()
    if(opened()) return(character())
    pc_recovery_list(own)
  })
  output$recovery_options <- renderUI({
    files <- candidates()
    if(!length(files)) return(NULL)
    labels <- vapply(files,function(f) {
      title <- tryCatch(pc_load_project(f)$study_name,error=function(e) "Unreadable snapshot")
      if(is.null(title)) title <- "Untitled study"
      paste(title,"•",format(file.mtime(f),"%Y-%m-%d %H:%M"))
    },character(1))
    div(class="card-surface recovery-choice",h3("Recover an unsaved study"),
        p("A previous window closed unexpectedly. Open a separate copy to review before saving."),
        selectInput("recovery_file","Local snapshots",setNames(seq_along(files),labels),selectize=FALSE),
        actionButton("recover_study","Open recovered copy"),actionButton("discard_snapshot","Discard…"))
  })
  selected <- function() {
    req(!opened())
    f <- candidates()[as.integer(input$recovery_file)]
    if(length(f)!=1L || is.na(f) || !f %in% pc_recovery_list(own)) stop("Snapshot unavailable. Reopen the welcome window.")
    f
  }
  report <- function(e) showNotification(conditionMessage(e),type="error")
  observeEvent(input$recover_study,tryCatch({
    f <- selected();p <- pc_load_project(f)
    title <- if(is.null(p$study_name)) "Untitled study" else p$study_name
    p$study_name <- paste0(substr(title,1L,84L)," (recovered)")
    restore(p,p$study_name,path="")
    saved("recovery-needs-save")
    recovered(f)
    showNotification("Recovered a separate copy. Save As to keep this study.",duration=8)
  },error=report))
  pending <- reactiveVal(NULL)
  observeEvent(input$discard_snapshot,tryCatch({
    pending(selected())
    showModal(modalDialog(title="Discard this recovery snapshot?",
      "This removes the selected recovery file permanently. Your saved study is unaffected.",
      footer=tagList(modalButton("Cancel"),actionButton("discard_confirm","Discard snapshot"))))
  },error=report))
  observeEvent(input$discard_confirm,tryCatch({
    f <- selected()
    if(!identical(f,pending())) stop("The selection changed.")
    unlink(c(f,paste0(f,".prev")))
    removeModal();pending(NULL);refresh(refresh()+1L)
  },error=report))
  invisible(list(own=own))
}
