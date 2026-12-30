import 'dart:io';
import 'package:test/test.dart';

/// Check the permissions the host actually enforces on the stored data.
void expectPrivateAccess(String path, int unixMode) {
  if (!Platform.isWindows) {
    expect(FileStat.statSync(path).mode & 0x1ff, unixMode);
    return;
  }
  final result = Process.runSync(
    'powershell.exe',
    [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      r'''$ErrorActionPreference = 'Stop'
$path = $env:MAPRISMA_TEST_ACL_PATH
$acl = if ([IO.Directory]::Exists($path)) { [IO.Directory]::GetAccessControl($path) } else { [IO.File]::GetAccessControl($path) }
$sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
if ([IO.Directory]::Exists($path) -and (!$acl.AreAccessRulesProtected -or $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $sid)) { throw 'Incorrect directory owner or inherited permissions' }
$rules = $acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier])
$owners = @($rules | Where-Object AccessControlType -eq Allow | ForEach-Object { $_.IdentityReference.Value })
# OWNER RIGHTS applies to the actual owner. Only accept it on a protected
# object owned by the current account, even under an elevated runner.
if ($owners -contains 'S-1-3-4') {
  if (!$acl.AreAccessRulesProtected -or $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $sid) { throw 'Unsafe owner rights' }
} elseif ($owners -notcontains $sid) { throw 'User access missing' }
foreach ($owner in $owners) {
  if ($owner -notin @($sid, 'S-1-5-18', 'S-1-3-4')) {
    if ($owner -eq 'S-1-5-32-544') { throw 'Administrators access' }
    throw 'Unexpected additional access'
  }
}
''',
    ],
    environment: {'MAPRISMA_TEST_ACL_PATH': path},
  );
  expect(
    result.exitCode,
    0,
    reason: 'Unexpected ACL on $path: ${result.stderr}',
  );
}
