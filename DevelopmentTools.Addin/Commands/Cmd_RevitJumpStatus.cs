using System;
using System.Diagnostics;
using System.Threading;
using Autodesk.Revit.Attributes;
using Autodesk.Revit.DB;
using Autodesk.Revit.UI;
using DevelopmentTools.Core;

namespace DevelopmentTools.Commands
{
    /// <summary>確認（必要時啟動）BEAI 跳轉服務，並在瀏覽器開狀態頁。不讀寫模型。</summary>
    [Transaction(TransactionMode.ReadOnly)]
    [Regeneration(RegenerationOption.Manual)]
    public class Cmd_RevitJumpStatus : IExternalCommand
    {
        public Result Execute(ExternalCommandData commandData, ref string message, ElementSet elements)
        {
            try
            {
                if (!RevitJumpLauncher.IsListening())
                {
                    if (!RevitJumpLauncher.EnsureStarted(null))
                    {
                        TaskDialog.Show("跳轉服務", "找不到跳轉服務腳本：\n" + RevitJumpLauncher.ScriptPath + "\n\n請重新安裝或更新 RTS。");
                        return Result.Failed;
                    }
                    for (int i = 0; i < 20 && !RevitJumpLauncher.IsListening(); i++) Thread.Sleep(250);
                }

                if (!RevitJumpLauncher.IsListening())
                {
                    TaskDialog.Show("跳轉服務", "跳轉服務沒有回應（127.0.0.1:" + RevitJumpLauncher.Port + "）。\n可能被防毒或 PowerShell 執行原則擋下。");
                    return Result.Failed;
                }

                Process.Start(new ProcessStartInfo(RevitJumpLauncher.StatusUrl) { UseShellExecute = true });
                return Result.Succeeded;
            }
            catch (Exception ex)
            {
                message = ex.Message;
                return Result.Failed;
            }
        }
    }
}
