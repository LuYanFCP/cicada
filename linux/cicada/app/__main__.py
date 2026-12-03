import sys

if "--mcp" in sys.argv[1:]:
    from ..core.meeting_mcp import run
    from ..core.support import Paths

    if "--dev" in sys.argv[1:]:
        Paths.dev = True
    sys.exit(run())

from .main import main

sys.exit(main())
