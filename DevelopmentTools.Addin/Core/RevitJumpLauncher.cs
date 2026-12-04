using System;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Sockets;

namespace DevelopmentTools.Core
{
    /// <summary>
    /// BEAI 儀表板「在 Revit 開啟」跳轉服務（App\Tools\RevitJump\revit_jump.ps1）。
    /// 服務只聽 127.0.0.1:8791，只做開圖紙、選取、縮放，不寫模型、不關視窗。
    /// RTS 啟動時代為啟動，取代同事安裝包放在「啟動」資料夾的捷徑；服務已在跑就不再啟動。
    /// 腳本放在 RTS 安裝目錄（非系統碟），不複製到 C 槽。
    /// </summary>
    public static class RevitJumpLauncher
    {
        public const int Port = 8791;
        public static string StatusUrl { get { return "http://127.0.0.1:" + Port + "/status"; } }

        public static string ScriptPath
        {
            get { return Path.Combine(InstallLocation.CurrentAppDir, "Tools", "RevitJump", "revit_jump.ps1"); }
        }

        public static bool IsListening()
        {
            try
            {
                using (var client = new TcpClient())
                {
                    var connect = client.BeginConnect(IPAddress.Loopback, Port, null, null);
                    bool ok = connect.AsyncWaitHandle.WaitOne(300);
                    if (ok) client.EndConnect(connect);
                    return ok && client.Connected;
                }
            }
            catch
            {
                return false;
            }
        }

        /// <summary>服務沒在跑就啟動；回傳是否已在跑或已送出啟動。失敗只記錄，不影響 RTS 其他功能。</summary>
        public static bool EnsureStarted(Action<string> log)
        {
            try
            {
                if (IsListening()) return true;
                string script = ScriptPath;
                if (!File.Exists(script))
                {
                    log?.Invoke("跳轉服務腳本不存在，略過啟動：" + script);
                    return false;
                }

                var startInfo = new ProcessStartInfo
                {
                    FileName = "powershell.exe",
                    Arguments = "-NoLogo -NoProfile -ExecutionPolicy RemoteSigned -WindowStyle Hidden -File \"" + script + "\"",
                    WorkingDirectory = Path.GetDirectoryName(script),
                    UseShellExecute = false,
                    CreateNoWindow = true
                };
                Process.Start(startInfo);
                log?.Invoke("已啟動 BEAI Revit 跳轉服務（127.0.0.1:" + Port + "）。");
                return true;
            }
            catch (Exception ex)
            {
                log?.Invoke("啟動跳轉服務失敗：" + ex.Message);
                return false;
            }
        }
    }
}
