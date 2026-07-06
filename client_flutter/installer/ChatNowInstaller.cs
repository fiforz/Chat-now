using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

namespace ChatNowInstaller
{
    internal static class Program
    {
        private const string AppName = "Chat-now";
        private const string VersionName = "0.2.4";
        private const int BuildNumber = 29;
        private const string Publisher = "Chat-now";
        private const string RegistryPath = @"Software\Chat-now";
        private const string UninstallRegistryPath =
            @"Software\Microsoft\Windows\CurrentVersion\Uninstall\Chat-now";
        private const string PayloadResourceName = "ChatNowPayload";
        private const string UninstallerFileName = "Chat-now-Uninstall.exe";
        private const string AttachmentCacheDirectoryName = "Chat-now-cache";

        [STAThread]
        private static void Main(string[] args)
        {
            if (args.Length > 0 &&
                string.Equals(args[0], "/finish-uninstall", StringComparison.OrdinalIgnoreCase))
            {
                var installPath = args.Length > 1 ? args[1] : string.Empty;
                var removeUserData = args.Length > 2 && args[2] == "1";
                FinishUninstall(installPath, removeUserData);
                return;
            }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

#if UNINSTALL_ONLY
            Application.Run(new UninstallerForm(FindExistingInstallPath()));
#else
            if (args.Length > 0 &&
                string.Equals(args[0], "/uninstall", StringComparison.OrdinalIgnoreCase))
            {
                Application.Run(new UninstallerForm(FindExistingInstallPath()));
                return;
            }

            Application.Run(new InstallerForm());
#endif
        }

        private sealed class InstallerForm : Form
        {
            private readonly TextBox installPathBox;
            private readonly Label statusLabel;
            private readonly ProgressBar progressBar;
            private readonly CheckBox desktopShortcutBox;
            private readonly Button installButton;
            private readonly Button cancelButton;

            public InstallerForm()
            {
                Text = AppName + " 安装向导";
                ClientSize = new Size(650, 370);
                FormBorderStyle = FormBorderStyle.FixedDialog;
                MaximizeBox = false;
                StartPosition = FormStartPosition.CenterScreen;
                Font = new Font("Microsoft YaHei UI", 9F);

                var titleLabel = new Label
                {
                    Text = "安装 " + AppName,
                    Font = new Font("Microsoft YaHei UI", 18F, FontStyle.Bold),
                    Location = new Point(28, 26),
                    AutoSize = true
                };
                Controls.Add(titleLabel);

                var versionLabel = new Label
                {
                    Text = "版本 " + VersionName + "（Build " + BuildNumber + "）",
                    Location = new Point(31, 68),
                    AutoSize = true
                };
                Controls.Add(versionLabel);

                var existingPath = FindExistingInstallPath();
                var defaultPath = existingPath ?? Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "Programs",
                    AppName);

                var hintLabel = new Label
                {
                    Text = existingPath == null
                        ? "请选择安装位置。安装器会把完整 Release 文件复制到该文件夹，并安装卸载程序。"
                        : "检测到旧版本安装位置，继续安装会直接覆盖更新，并刷新卸载程序。",
                    Location = new Point(31, 104),
                    Size = new Size(585, 36)
                };
                Controls.Add(hintLabel);

                var pathLabel = new Label
                {
                    Text = "安装位置",
                    Location = new Point(31, 150),
                    AutoSize = true
                };
                Controls.Add(pathLabel);

                installPathBox = new TextBox
                {
                    Text = defaultPath,
                    Location = new Point(34, 174),
                    Size = new Size(485, 27)
                };
                Controls.Add(installPathBox);

                var browseButton = new Button
                {
                    Text = "浏览...",
                    Location = new Point(529, 173),
                    Size = new Size(86, 29)
                };
                browseButton.Click += BrowseButtonOnClick;
                Controls.Add(browseButton);

                desktopShortcutBox = new CheckBox
                {
                    Text = "安装完成后在桌面创建快捷方式",
                    Checked = true,
                    Location = new Point(34, 218),
                    Size = new Size(360, 26)
                };
                Controls.Add(desktopShortcutBox);

                progressBar = new ProgressBar
                {
                    Location = new Point(34, 257),
                    Size = new Size(581, 18),
                    Minimum = 0,
                    Maximum = 100
                };
                Controls.Add(progressBar);

                statusLabel = new Label
                {
                    Text = "准备安装",
                    Location = new Point(34, 286),
                    Size = new Size(581, 24)
                };
                Controls.Add(statusLabel);

                installButton = new Button
                {
                    Text = "开始安装",
                    Location = new Point(419, 326),
                    Size = new Size(96, 32)
                };
                installButton.Click += InstallButtonOnClick;
                Controls.Add(installButton);

                cancelButton = new Button
                {
                    Text = "取消",
                    Location = new Point(525, 326),
                    Size = new Size(90, 32)
                };
                cancelButton.Click += delegate { Close(); };
                Controls.Add(cancelButton);
            }

            private void BrowseButtonOnClick(object sender, EventArgs e)
            {
                using (var dialog = new FolderBrowserDialog())
                {
                    dialog.Description = "选择 Chat-now 安装位置";
                    dialog.SelectedPath = installPathBox.Text.Trim();
                    if (dialog.ShowDialog(this) == DialogResult.OK)
                    {
                        installPathBox.Text = dialog.SelectedPath;
                    }
                }
            }

            private void InstallButtonOnClick(object sender, EventArgs e)
            {
                var installPath = NormalizeInstallPath(installPathBox.Text.Trim());
                if (string.IsNullOrWhiteSpace(installPath))
                {
                    MessageBox.Show(this, "请先选择安装位置。", AppName, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    return;
                }
                installPathBox.Text = installPath;

                installButton.Enabled = false;
                cancelButton.Enabled = false;

                try
                {
                    Install(installPath);
                    progressBar.Value = 100;
                    statusLabel.Text = "安装完成";
                    MessageBox.Show(
                        this,
                        "安装完成，桌面快捷方式和卸载入口已创建。",
                        AppName,
                        MessageBoxButtons.OK,
                        MessageBoxIcon.Information);
                    Close();
                }
                catch (Exception ex)
                {
                    statusLabel.Text = "安装失败：" + ex.Message;
                    MessageBox.Show(this, "安装失败：\r\n" + ex.Message, AppName, MessageBoxButtons.OK, MessageBoxIcon.Error);
                    installButton.Enabled = true;
                    cancelButton.Enabled = true;
                }
            }

            private void Install(string installPath)
            {
                installPath = NormalizeInstallPath(installPath);
                var targetExe = Path.Combine(installPath, AppName + ".exe");

                statusLabel.Text = "正在检查旧版本";
                Application.DoEvents();
                StopRunningApp(string.Empty, true);

                statusLabel.Text = "正在创建安装目录";
                progressBar.Value = 10;
                Application.DoEvents();
                Directory.CreateDirectory(installPath);

                statusLabel.Text = "正在复制程序文件";
                progressBar.Value = 25;
                Application.DoEvents();
                ExtractPayload(installPath);

                statusLabel.Text = "正在创建卸载程序";
                progressBar.Value = 74;
                Application.DoEvents();
                EnsureUninstaller(installPath);

                statusLabel.Text = "正在创建快捷方式";
                progressBar.Value = 82;
                Application.DoEvents();
                if (desktopShortcutBox.Checked)
                {
                    CreateDesktopShortcut(targetExe, installPath);
                }
                CreateStartMenuShortcuts(installPath);

                statusLabel.Text = "正在保存安装信息";
                progressBar.Value = 92;
                Application.DoEvents();
                SaveInstallInfo(installPath);
            }

            private static string NormalizeInstallPath(string installPath)
            {
                if (string.IsNullOrWhiteSpace(installPath))
                {
                    return string.Empty;
                }
                var fullPath = Path.GetFullPath(Environment.ExpandEnvironmentVariables(installPath));
                var trimmed = fullPath.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
                var leaf = Path.GetFileName(trimmed);
                if (!string.Equals(leaf, AppName, StringComparison.OrdinalIgnoreCase))
                {
                    trimmed = Path.Combine(trimmed, AppName);
                }
                return trimmed;
            }

            private static void ExtractPayload(string installPath)
            {
                var assembly = Assembly.GetExecutingAssembly();
                using (var stream = assembly.GetManifestResourceStream(PayloadResourceName))
                {
                    if (stream == null)
                    {
                        throw new InvalidOperationException("安装包缺少程序文件。");
                    }

                    using (var archive = new ZipArchive(stream, ZipArchiveMode.Read))
                    {
                        var root = Path.GetFullPath(installPath);
                        if (!root.EndsWith(Path.DirectorySeparatorChar.ToString()))
                        {
                            root += Path.DirectorySeparatorChar;
                        }

                        foreach (var entry in archive.Entries)
                        {
                            var destinationPath = Path.GetFullPath(Path.Combine(root, entry.FullName));
                            if (!destinationPath.StartsWith(root, StringComparison.OrdinalIgnoreCase))
                            {
                                throw new InvalidOperationException("安装包中包含无效路径。");
                            }

                            if (string.IsNullOrEmpty(entry.Name))
                            {
                                Directory.CreateDirectory(destinationPath);
                                continue;
                            }

                            Directory.CreateDirectory(Path.GetDirectoryName(destinationPath));
                            entry.ExtractToFile(destinationPath, true);
                        }
                    }
                }
            }

            private static void EnsureUninstaller(string installPath)
            {
                var uninstallerPath = Path.Combine(installPath, UninstallerFileName);
                if (!File.Exists(uninstallerPath))
                {
                    File.Copy(Application.ExecutablePath, uninstallerPath, true);
                }
            }
        }

        private sealed class UninstallerForm : Form
        {
            private readonly string installPath;
            private readonly RadioButton keepUserDataButton;
            private readonly RadioButton removeAllButton;
            private readonly Button uninstallButton;
            private readonly Button cancelButton;
            private readonly Label statusLabel;

            public UninstallerForm(string detectedInstallPath)
            {
                installPath = detectedInstallPath ?? string.Empty;

                Text = AppName + " 卸载";
                ClientSize = new Size(620, 330);
                FormBorderStyle = FormBorderStyle.FixedDialog;
                MaximizeBox = false;
                StartPosition = FormStartPosition.CenterScreen;
                Font = new Font("Microsoft YaHei UI", 9F);

                var titleLabel = new Label
                {
                    Text = "卸载 " + AppName,
                    Font = new Font("Microsoft YaHei UI", 18F, FontStyle.Bold),
                    Location = new Point(28, 26),
                    AutoSize = true
                };
                Controls.Add(titleLabel);

                var pathLabel = new Label
                {
                    Text = string.IsNullOrWhiteSpace(installPath)
                        ? "未检测到安装目录，将只清理快捷方式和安装记录。"
                        : "安装目录：" + installPath,
                    Location = new Point(31, 76),
                    Size = new Size(550, 38)
                };
                Controls.Add(pathLabel);

                keepUserDataButton = new RadioButton
                {
                    Text = "只删除软件，保留用户信息、登录状态和聊天缓存",
                    Checked = true,
                    Location = new Point(34, 130),
                    Size = new Size(520, 26)
                };
                Controls.Add(keepUserDataButton);

                removeAllButton = new RadioButton
                {
                    Text = "彻底清除：删除软件、用户信息、登录状态、聊天缓存和安装记录",
                    Location = new Point(34, 164),
                    Size = new Size(550, 26)
                };
                Controls.Add(removeAllButton);

                var warningLabel = new Label
                {
                    Text = "选择彻底清除后，本机保存的 token、好友/消息缓存会被删除，无法恢复。",
                    ForeColor = Color.FromArgb(160, 40, 30),
                    Location = new Point(52, 198),
                    Size = new Size(540, 24)
                };
                Controls.Add(warningLabel);

                statusLabel = new Label
                {
                    Text = "请选择卸载方式",
                    Location = new Point(34, 242),
                    Size = new Size(550, 24)
                };
                Controls.Add(statusLabel);

                uninstallButton = new Button
                {
                    Text = "开始卸载",
                    Location = new Point(397, 286),
                    Size = new Size(96, 32)
                };
                uninstallButton.Click += UninstallButtonOnClick;
                Controls.Add(uninstallButton);

                cancelButton = new Button
                {
                    Text = "取消",
                    Location = new Point(505, 286),
                    Size = new Size(86, 32)
                };
                cancelButton.Click += delegate { Close(); };
                Controls.Add(cancelButton);
            }

            private void UninstallButtonOnClick(object sender, EventArgs e)
            {
                var removeUserData = removeAllButton.Checked;
                if (removeUserData)
                {
                    var confirm = MessageBox.Show(
                        this,
                        "确定要彻底清除 Chat-now 的本机用户信息、登录状态和聊天缓存吗？",
                        AppName,
                        MessageBoxButtons.YesNo,
                        MessageBoxIcon.Warning);
                    if (confirm != DialogResult.Yes)
                    {
                        return;
                    }
                }

                uninstallButton.Enabled = false;
                cancelButton.Enabled = false;

                try
                {
                    statusLabel.Text = "正在结束后台进程";
                    Application.DoEvents();
                    KillRunningAppProcesses();

                    statusLabel.Text = "正在清理快捷方式和安装记录";
                    Application.DoEvents();
                    DeleteShortcuts();
                    DeleteInstallInfo(removeUserData);

                    statusLabel.Text = "正在删除程序文件";
                    Application.DoEvents();
                    StartCleanupHelper(installPath, removeUserData);

                    MessageBox.Show(
                        this,
                        removeUserData
                            ? "卸载已开始，程序文件和本机用户数据将被清除。"
                            : "卸载已开始，程序文件将被删除，本机用户数据会保留。",
                        AppName,
                        MessageBoxButtons.OK,
                        MessageBoxIcon.Information);
                    Close();
                }
                catch (Exception ex)
                {
                    statusLabel.Text = "卸载失败：" + ex.Message;
                    MessageBox.Show(this, "卸载失败：\r\n" + ex.Message, AppName, MessageBoxButtons.OK, MessageBoxIcon.Error);
                    uninstallButton.Enabled = true;
                    cancelButton.Enabled = true;
                }
            }
        }

        private static void StopRunningApp(string targetExe, bool askBeforeClosing)
        {
            foreach (var process in Process.GetProcessesByName(AppName))
            {
                try
                {
                    var sameTarget = string.IsNullOrWhiteSpace(targetExe);
                    try
                    {
                        sameTarget = sameTarget || string.Equals(
                            Path.GetFullPath(process.MainModule.FileName),
                            Path.GetFullPath(targetExe),
                            StringComparison.OrdinalIgnoreCase);
                    }
                    catch
                    {
                        sameTarget = true;
                    }

                    if (!sameTarget)
                    {
                        continue;
                    }

                    if (askBeforeClosing)
                    {
                        var result = MessageBox.Show(
                            AppName + " 正在运行。继续操作前需要关闭它，是否自动关闭并继续？",
                            AppName,
                            MessageBoxButtons.YesNo,
                            MessageBoxIcon.Question);

                        if (result != DialogResult.Yes)
                        {
                            throw new InvalidOperationException("请先关闭正在运行的 " + AppName + " 后再继续。");
                        }
                    }

                    process.CloseMainWindow();
                    if (!process.WaitForExit(5000))
                    {
                        process.Kill();
                        process.WaitForExit(5000);
                    }
                }
                catch (InvalidOperationException)
                {
                    throw;
                }
                catch
                {
                    throw new InvalidOperationException("无法关闭正在运行的 " + AppName + "，请手动关闭后重试。");
                }
            }
        }

        private static void KillRunningAppProcesses()
        {
            foreach (var process in Process.GetProcessesByName(AppName))
            {
                try
                {
                    if (process.Id == Process.GetCurrentProcess().Id)
                    {
                        continue;
                    }

                    process.Kill();
                    process.WaitForExit(5000);
                }
                catch
                {
                }
            }
        }

        private static void CreateDesktopShortcut(string targetExe, string workingDirectory)
        {
            var desktop = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
            CreateShortcut(
                Path.Combine(desktop, AppName + ".lnk"),
                targetExe,
                string.Empty,
                workingDirectory,
                AppName,
                targetExe + ",0");
        }

        private static void CreateStartMenuShortcuts(string installPath)
        {
            var programs = Environment.GetFolderPath(Environment.SpecialFolder.Programs);
            var folder = Path.Combine(programs, AppName);
            Directory.CreateDirectory(folder);

            var targetExe = Path.Combine(installPath, AppName + ".exe");
            var uninstaller = Path.Combine(installPath, UninstallerFileName);

            CreateShortcut(
                Path.Combine(folder, AppName + ".lnk"),
                targetExe,
                string.Empty,
                installPath,
                AppName,
                targetExe + ",0");

            CreateShortcut(
                Path.Combine(folder, "卸载 " + AppName + ".lnk"),
                uninstaller,
                "/uninstall",
                installPath,
                "卸载 " + AppName,
                targetExe + ",0");
        }

        private static void CreateShortcut(
            string shortcutPath,
            string targetPath,
            string arguments,
            string workingDirectory,
            string description,
            string iconLocation)
        {
            var shellType = Type.GetTypeFromProgID("WScript.Shell");
            if (shellType == null)
            {
                throw new InvalidOperationException("无法创建快捷方式。");
            }

            var shell = Activator.CreateInstance(shellType);
            var shortcut = shellType.InvokeMember(
                "CreateShortcut",
                BindingFlags.InvokeMethod,
                null,
                shell,
                new object[] { shortcutPath });

            var shortcutType = shortcut.GetType();
            shortcutType.InvokeMember("TargetPath", BindingFlags.SetProperty, null, shortcut, new object[] { targetPath });
            shortcutType.InvokeMember("Arguments", BindingFlags.SetProperty, null, shortcut, new object[] { arguments });
            shortcutType.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, shortcut, new object[] { workingDirectory });
            shortcutType.InvokeMember("IconLocation", BindingFlags.SetProperty, null, shortcut, new object[] { iconLocation });
            shortcutType.InvokeMember("Description", BindingFlags.SetProperty, null, shortcut, new object[] { description });
            shortcutType.InvokeMember("Save", BindingFlags.InvokeMethod, null, shortcut, null);

            if (Marshal.IsComObject(shortcut))
            {
                Marshal.FinalReleaseComObject(shortcut);
            }
            if (Marshal.IsComObject(shell))
            {
                Marshal.FinalReleaseComObject(shell);
            }
        }

        private static void SaveInstallInfo(string installPath)
        {
            var exePath = Path.Combine(installPath, AppName + ".exe");
            var uninstallerPath = Path.Combine(installPath, UninstallerFileName);

            using (var key = Registry.CurrentUser.CreateSubKey(RegistryPath))
            {
                key.SetValue("InstallPath", installPath, RegistryValueKind.String);
                key.SetValue("VersionName", VersionName, RegistryValueKind.String);
                key.SetValue("BuildNumber", BuildNumber, RegistryValueKind.DWord);
                key.SetValue("ExePath", exePath, RegistryValueKind.String);
                key.SetValue("UninstallerPath", uninstallerPath, RegistryValueKind.String);
            }

            using (var key = Registry.CurrentUser.CreateSubKey(UninstallRegistryPath))
            {
                key.SetValue("DisplayName", AppName, RegistryValueKind.String);
                key.SetValue("DisplayVersion", VersionName, RegistryValueKind.String);
                key.SetValue("Publisher", Publisher, RegistryValueKind.String);
                key.SetValue("InstallLocation", installPath, RegistryValueKind.String);
                key.SetValue("DisplayIcon", exePath, RegistryValueKind.String);
                key.SetValue("UninstallString", Quote(uninstallerPath) + " /uninstall", RegistryValueKind.String);
                key.SetValue("QuietUninstallString", Quote(uninstallerPath) + " /uninstall", RegistryValueKind.String);
                key.SetValue("NoModify", 1, RegistryValueKind.DWord);
                key.SetValue("NoRepair", 1, RegistryValueKind.DWord);
                key.SetValue("EstimatedSize", EstimateDirectorySizeKb(installPath), RegistryValueKind.DWord);
                key.SetValue("InstallDate", DateTime.Now.ToString("yyyyMMdd"), RegistryValueKind.String);
            }
        }

        private static void DeleteInstallInfo(bool removeUserData)
        {
            Registry.CurrentUser.DeleteSubKeyTree(UninstallRegistryPath, false);
            if (removeUserData)
            {
                Registry.CurrentUser.DeleteSubKeyTree(RegistryPath, false);
            }
            else
            {
                using (var key = Registry.CurrentUser.OpenSubKey(RegistryPath, true))
                {
                    if (key != null)
                    {
                        key.DeleteValue("InstallPath", false);
                        key.DeleteValue("ExePath", false);
                        key.DeleteValue("UninstallerPath", false);
                    }
                }
            }
        }

        private static void DeleteShortcuts()
        {
            TryDeleteFile(Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
                AppName + ".lnk"));

            var startMenuFolder = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.Programs),
                AppName);
            TryDeleteFile(Path.Combine(startMenuFolder, AppName + ".lnk"));
            TryDeleteFile(Path.Combine(startMenuFolder, "卸载 " + AppName + ".lnk"));
            TryDeleteDirectoryIfEmpty(startMenuFolder);
        }

        private static void StartCleanupHelper(string installPath, bool removeUserData)
        {
            if (string.IsNullOrWhiteSpace(installPath))
            {
                if (removeUserData)
                {
                    DeleteUserData();
                }
                return;
            }

            var helperDir = Path.Combine(Path.GetTempPath(), AppName + "-uninstall-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(helperDir);
            var helperExe = Path.Combine(helperDir, UninstallerFileName);
            File.Copy(Application.ExecutablePath, helperExe, true);

            var arguments = "/finish-uninstall " + Quote(installPath) + " " + (removeUserData ? "1" : "0");
            Process.Start(new ProcessStartInfo
            {
                FileName = helperExe,
                Arguments = arguments,
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = ProcessWindowStyle.Hidden
            });
        }

        private static void FinishUninstall(string installPath, bool removeUserData)
        {
            Thread.Sleep(1500);
            if (removeUserData)
            {
                DeleteUserData();
            }

            if (!string.IsNullOrWhiteSpace(installPath))
            {
                if (removeUserData)
                {
                    TryDeleteDirectoryWithRetry(installPath, 16, 500);
                }
                else
                {
                    TryDeleteProgramFilesPreservingCache(installPath, 16, 500);
                }
            }

            DeleteSelfLater();
        }

        private static void DeleteUserData()
        {
            TryDeleteDirectoryWithRetry(GetUserDataDirectory(), 6, 250);
            Registry.CurrentUser.DeleteSubKeyTree(RegistryPath, false);
            Registry.CurrentUser.DeleteSubKeyTree(UninstallRegistryPath, false);
        }

        private static string FindExistingInstallPath()
        {
            using (var key = Registry.CurrentUser.OpenSubKey(RegistryPath))
            {
                var path = key == null ? null : key.GetValue("InstallPath") as string;
                if (IsUsableInstallPath(path))
                {
                    return path;
                }
            }

            using (var key = Registry.CurrentUser.OpenSubKey(UninstallRegistryPath))
            {
                var path = key == null ? null : key.GetValue("InstallLocation") as string;
                if (IsUsableInstallPath(path))
                {
                    return path;
                }
            }

            var localPrograms = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Programs",
                AppName);
            if (IsUsableInstallPath(localPrograms))
            {
                return localPrograms;
            }

            return null;
        }

        private static bool IsUsableInstallPath(string path)
        {
            if (string.IsNullOrWhiteSpace(path))
            {
                return false;
            }

            return File.Exists(Path.Combine(path, AppName + ".exe")) ||
                   File.Exists(Path.Combine(path, UninstallerFileName));
        }

        private static string GetUserDataDirectory()
        {
            var appData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
            return Path.Combine(appData, AppName);
        }

        private static int EstimateDirectorySizeKb(string path)
        {
            try
            {
                long total = 0;
                foreach (var file in Directory.GetFiles(path, "*", SearchOption.AllDirectories))
                {
                    total += new FileInfo(file).Length;
                }
                return (int)Math.Max(1, total / 1024);
            }
            catch
            {
                return 1;
            }
        }

        private static void TryDeleteFile(string path)
        {
            try
            {
                if (File.Exists(path))
                {
                    File.Delete(path);
                }
            }
            catch
            {
            }
        }

        private static void TryDeleteDirectoryIfEmpty(string path)
        {
            try
            {
                if (Directory.Exists(path) && Directory.GetFileSystemEntries(path).Length == 0)
                {
                    Directory.Delete(path, false);
                }
            }
            catch
            {
            }
        }

        private static void TryDeleteDirectoryWithRetry(string path, int attempts, int delayMilliseconds)
        {
            if (string.IsNullOrWhiteSpace(path))
            {
                return;
            }

            for (var i = 0; i < attempts; i++)
            {
                try
                {
                    if (Directory.Exists(path))
                    {
                        Directory.Delete(path, true);
                    }
                    return;
                }
                catch
                {
                    Thread.Sleep(delayMilliseconds);
                }
            }
        }

        private static void TryDeleteProgramFilesPreservingCache(string path, int attempts, int delayMilliseconds)
        {
            if (string.IsNullOrWhiteSpace(path))
            {
                return;
            }

            for (var i = 0; i < attempts; i++)
            {
                try
                {
                    if (!Directory.Exists(path))
                    {
                        return;
                    }

                    foreach (var file in Directory.GetFiles(path))
                    {
                        File.Delete(file);
                    }

                    foreach (var directory in Directory.GetDirectories(path))
                    {
                        var name = Path.GetFileName(directory);
                        if (string.Equals(name, AttachmentCacheDirectoryName, StringComparison.OrdinalIgnoreCase))
                        {
                            continue;
                        }

                        Directory.Delete(directory, true);
                    }

                    TryDeleteDirectoryIfEmpty(path);
                    return;
                }
                catch
                {
                    Thread.Sleep(delayMilliseconds);
                }
            }
        }

        private static void DeleteSelfLater()
        {
            try
            {
                var currentExe = Application.ExecutablePath;
                var currentDir = Path.GetDirectoryName(currentExe);
                var command = "/c timeout /t 2 /nobreak > nul & del /f /q " +
                    Quote(currentExe) +
                    " > nul 2> nul & rmdir /q " +
                    Quote(currentDir) +
                    " > nul 2> nul";

                Process.Start(new ProcessStartInfo
                {
                    FileName = "cmd.exe",
                    Arguments = command,
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    WindowStyle = ProcessWindowStyle.Hidden
                });
            }
            catch
            {
            }
        }

        private static string Quote(string value)
        {
            return "\"" + value.Replace("\"", "\\\"") + "\"";
        }
    }
}
