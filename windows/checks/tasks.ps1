# The NvidiaCacheClean or WslCompact task is missing or last failed.
# NOTE: ASCII-only on purpose so it parses under Windows PowerShell 5.1 (used by scheduled tasks).

function Get-TaskFindings {
  $found = @()
  foreach ($name in 'NvidiaCacheClean', 'WslCompact') {
    $task = Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue
    if (-not $task) { $found += "task ${name}: not registered"; continue }
    $code = (Get-ScheduledTaskInfo -TaskName $name).LastTaskResult
    # 267011 (0x41303): has not yet run. 267009 (0x41301): running now.
    if ($code -ne 0 -and $code -ne 267011 -and $code -ne 267009) {
      $found += ('task {0}: last result 0x{1:X} ({1})' -f $name, [uint32]$code)
    }
  }
  $found
}
