import 'dart:io';

class WindowsFilePicker {
  static Future<String?> pickFile({bool imagesOnly = false}) async {
    if (!Platform.isWindows) {
      return null;
    }
    final filter = imagesOnly
        ? '图片文件|*.png;*.jpg;*.jpeg;*.gif;*.webp;*.bmp|所有文件|*.*'
        : '所有文件|*.*';
    final script = '''
[Console]::OutputEncoding=[System.Text.UTF8Encoding]::new(\$false)
Add-Type -AssemblyName System.Windows.Forms
\$dialog = New-Object System.Windows.Forms.OpenFileDialog
\$dialog.Filter = '$filter'
\$dialog.Multiselect = \$false
if (\$dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::WriteLine(\$dialog.FileName)
}
''';
    final result = await Process.run(
      'powershell',
      ['-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-Command', script],
      runInShell: false,
    );
    if (result.exitCode != 0) {
      return null;
    }
    final path = '${result.stdout}'.trim();
    if (path.isEmpty) {
      return null;
    }
    return path;
  }

  static Future<String?> saveFile({
    required String suggestedName,
    bool imagesOnly = false,
  }) async {
    if (!Platform.isWindows) {
      return null;
    }
    final filter =
        imagesOnly ? 'PNG 图片|*.png|JPEG 图片|*.jpg;*.jpeg|所有文件|*.*' : '所有文件|*.*';
    final script = r'''
[Console]::OutputEncoding=[System.Text.UTF8Encoding]::new($false)
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.SaveFileDialog
$dialog.Filter = $env:CHAT_NOW_DIALOG_FILTER
$dialog.FileName = $env:CHAT_NOW_DIALOG_NAME
$dialog.OverwritePrompt = $true
if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::WriteLine($dialog.FileName)
}
''';
    final result = await Process.run(
      'powershell',
      ['-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-Command', script],
      runInShell: false,
      environment: {
        'CHAT_NOW_DIALOG_FILTER': filter,
        'CHAT_NOW_DIALOG_NAME': suggestedName,
      },
    );
    if (result.exitCode != 0) {
      return null;
    }
    final path = '${result.stdout}'.trim();
    if (path.isEmpty) {
      return null;
    }
    return path;
  }

  static Future<bool> copyImageToClipboard(String imagePath) async {
    if (!Platform.isWindows) {
      return false;
    }
    final script = r'''
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$source = $env:CHAT_NOW_IMAGE_PATH
$image = [System.Drawing.Image]::FromFile($source)
$bitmap = New-Object System.Drawing.Bitmap($image)
$image.Dispose()
[System.Windows.Forms.Clipboard]::SetImage($bitmap)
''';
    final result = await Process.run(
      'powershell',
      ['-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-Command', script],
      runInShell: false,
      environment: {'CHAT_NOW_IMAGE_PATH': imagePath},
    );
    return result.exitCode == 0;
  }

  static Future<String?> attachmentPathFromClipboard() async {
    if (!Platform.isWindows) {
      return null;
    }
    final tempPath =
        '${Directory.systemTemp.path}${Platform.pathSeparator}chat_now_clipboard_${DateTime.now().microsecondsSinceEpoch}.png';
    final script = r'''
[Console]::OutputEncoding=[System.Text.UTF8Encoding]::new($false)
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
function Write-FirstExistingFile($items) {
  foreach ($item in $items) {
    if ($null -eq $item) { continue }
    $candidate = "$item".Trim().Trim('"')
    if ($candidate.Length -eq 0) { continue }
    if (Test-Path -LiteralPath $candidate -PathType Leaf) {
      [Console]::WriteLine((Resolve-Path -LiteralPath $candidate).Path)
      exit 0
    }
  }
}
try {
  $drop = Get-Clipboard -Format FileDropList -ErrorAction Stop
  Write-FirstExistingFile $drop
} catch {}
if ([System.Windows.Forms.Clipboard]::ContainsFileDropList()) {
  $files = [System.Windows.Forms.Clipboard]::GetFileDropList()
  if ($files.Count -gt 0) {
    Write-FirstExistingFile $files
  }
}
try {
  $text = Get-Clipboard -Raw -ErrorAction Stop
  if ($text) {
    Write-FirstExistingFile ($text -split "(`r`n|`n|`r)")
  }
} catch {}
if ([System.Windows.Forms.Clipboard]::ContainsImage()) {
  $image = [System.Windows.Forms.Clipboard]::GetImage()
  $target = $env:CHAT_NOW_CLIPBOARD_IMAGE
  $image.Save($target, [System.Drawing.Imaging.ImageFormat]::Png)
  [Console]::WriteLine($target)
  exit 0
}
''';
    final result = await Process.run(
      'powershell',
      ['-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-Command', script],
      runInShell: false,
      environment: {'CHAT_NOW_CLIPBOARD_IMAGE': tempPath},
    );
    if (result.exitCode != 0) {
      return null;
    }
    final path = '${result.stdout}'.trim();
    if (path.isEmpty || !File(path).existsSync()) {
      return null;
    }
    return path;
  }
}
