Wallpaper Setter Bypass (WSB)

USAGE (GUI):
1. Unzip this package to a folder of your choice.
2. Double-click "launcher.bat" to open the window.
3. Click "Browse..." and select an image (jpg, png, bmp, gif, tiff).
4. Choose a method:
   - COM (recommended): per-monitor, position styles, background color
   - SPI: applies to all monitors, rarely blocked
   - Registry: direct registry write, last resort if COM and SPI fail
5. Set the options of the chosen method:
   - COM: monitor (current, primary, all or a specific screen), position
     (Center, Tile, Stretch, Fit, Fill, Span) and background color
   - SPI: fullscreen or tile, stretch to fill, span across all monitors
   - Registry: fullscreen or tile
6. Click "Apply".
   Click "i" for a description of each method.

USAGE (Command Line):
1. Open Command Prompt or PowerShell in the folder where you unzipped the package.
2. Run:
   powershell -NoProfile -ExecutionPolicy Bypass -File "wallpaper_setter.ps1" -Path "C:\path\to\image.jpg" [Options]
3. Options:
   -Path <path>          Image file to apply (required for command line use)
   -Method <method>      COM (default), SPI or Registry
   -Help                 Show the full list of options

   COM method:
   -Monitor <value>      primary (default), current, all, or index (0, 1, 2...)
   -Position <value>     Center, Tile, Stretch, Fit, Fill (default), Span
   -BgColor <value>      Black (default), White, Gray, Dark Gray, Navy, Dark Green,
                         Maroon, or Custom:#RRGGBB

   SPI method:
   -DisplayMode <mode>   fullscreen (default) or tile
   -Stretch              Stretch the image to fill the screen (fullscreen only)
   -Spanned              Span the image across all monitors

   Registry method:
   -DisplayMode <mode>   fullscreen (default) or tile

   The exit code is 0 on success and 1 on failure.
