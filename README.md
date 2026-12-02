# Eiousee-icon-keeper
你还在担心桌面图标被打乱不能恢复吗？赶紧来试试Eiousee-icon-keeper吧！

此项目源于一次意外，我更新了显卡驱动，但是分辨率修改导致桌面图标全部被打乱

### 使用Eiousee-icon-keeper快捷保存/恢复桌面图标位置

> ![img1](img/1.jpg)

> ![img2](img/2.gif)

---

## 用法

| 文件                | 作用                                                         |
| ------------------- | ------------------------------------------------------------ |
| `save-icons.bat`    | 双击 = 保存当前桌面图标位置（存到 `saved-layouts\desktop-icons_*.json`） |
| `restore-icons.bat` | 双击 = 恢复到最近一次保存的位置（不重启 Explorer、无黑屏）   |

命令行方式：

```
powershell -NoProfile -ExecutionPolicy Bypass -File IconKeeper.ps1 -Action Save
powershell -NoProfile -ExecutionPolicy Bypass -File IconKeeper.ps1 -Action Restore
powershell -NoProfile -ExecutionPolicy Bypass -File IconKeeper.ps1 -Action Restore -File <json路径>
powershell -NoProfile -ExecutionPolicy Bypass -File IconKeeper.ps1 -List
```

## 自动备份（可选）

双击 `setup-auto-backup.bat`，按提示选择：

1. 每天固定时间（默认 21:00）
2. 每隔 N 小时（默认 6 小时）
3. 删除自动备份任务

命令行直设：

```
powershell -NoProfile -ExecutionPolicy Bypass -File Setup-AutoBackup.ps1 -Mode Daily -Time 21:00
powershell -NoProfile -ExecutionPolicy Bypass -File Setup-AutoBackup.ps1 -Mode Hourly -Hours 6
powershell -NoProfile -ExecutionPolicy Bypass -File Setup-AutoBackup.ps1 -Status
powershell -NoProfile -ExecutionPolicy Bypass -File Setup-AutoBackup.ps1 -Remove
```

任务名 `IconKeeper-AutoBackup`，只在当前用户登录时运行，随时可改可删。备份自动保留最近 40 份。

## 注意事项

- 桌面右键 → 查看 → "自动排列图标" 必须**不勾选**，否则恢复会被系统重新排列。
- 保存后新增的图标：恢复时保留原位；保存后被删除的图标：恢复时自动跳过。
- 恢复只调整已存在的图标，不会创建或删除任何桌面项。
- 每次运行都会写日志 `icon-keeper.log`，出问题看日志。
- 如果运行一次无法完全恢复全部图标位置，可以尝试运行多次恢复脚本
