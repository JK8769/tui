import ./terms
import os, strutils

type
  TuiEventType* = enum
    Key,        # User keystroke (single char)
    Esc,        # Escape sequence (arrows, etc)
    AiToken,    # AI stream token
    AiDone,     # AI stream finished
    SysInfo,    # System message or mode change
    Paste,      # Bracketed Paste event
    Mouse,      # Mouse click event
    Resize,     # Window resize event
    PtyData,    # Data from PTY
    PtyClosed,  # PTY Master FD closed
    FileDrop,   # File/directory path dropped (from paste detection)
    Custom      # Application-defined event (extensible via RootRef payload)

  FileDropKind* = enum
    DropFile, DropDir

  TuiEvent* = object
    case kind*: TuiEventType
    of Key, AiToken, SysInfo, Paste, PtyData, PtyClosed:
      str*: string
      fd*: int
    of Esc:
      esq*: EscapeSequence
      escShift*, escCtrl*, escAlt*: bool
    of Mouse:
      x*, y*: int
      down*, motion*: bool
      button*: int
      shift*, ctrl*, alt*: bool
    of FileDrop:
      path*: string
      dropKind*: FileDropKind
    of Custom:
      tag*: string       # Dispatch key (e.g. "app_mount", "app_unmount")
      payload*: RootRef  # Cast to concrete type based on tag
    of AiDone:
      chatId*: int       # Routes completion to the correct chat tab
    of Resize:
      discard

proc detectFileDrop*(text: string): TuiEvent =
  ## Check if pasted text is a single file/directory path.
  ## Returns a FileDrop event if detected, otherwise a Paste event.
  let trimmed = text.strip()
  # Must be a single line (no newlines) and non-empty
  if trimmed.len == 0 or '\n' in trimmed or '\r' in trimmed:
    return TuiEvent(kind: Paste, str: text)
  # Strip surrounding quotes (terminals sometimes quote paths with spaces)
  var p = trimmed
  if p.len >= 2 and p[0] == '\'' and p[^1] == '\'': p = p[1..^2]
  elif p.len >= 2 and p[0] == '"' and p[^1] == '"': p = p[1..^2]
  # Expand ~ to home dir
  if p.startsWith("~/"): p = getHomeDir() & p[2..^1]
  elif p == "~": p = getHomeDir()
  # Check if it exists on the filesystem
  if dirExists(p):
    return TuiEvent(kind: FileDrop, path: p, dropKind: DropDir)
  elif fileExists(p):
    return TuiEvent(kind: FileDrop, path: p, dropKind: DropFile)
  else:
    return TuiEvent(kind: Paste, str: text)
