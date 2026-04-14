import ./terms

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
    AppMount,   # External app mounted a page (from app_host)
    AppUnmount  # External app unmounted a page (from app_host)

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
    of AppMount:
      appPageId*: string
      appPane*: string
      appTitle*: string
      appMmapPath*: string
      appTtml*: string
    of AppUnmount:
      unmountPageId*: string
    of AiDone, Resize:
      discard
