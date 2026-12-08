# 项目维护约定

- 正式构建统一执行项目根目录的 `build-release.ps1`，唯一运行和分发路径为 `build/windows/x64/runner/Release`；不要额外复制出其他 Release、dist 或 output 目录。
- `flutter run` 默认生成 Debug，仅在确实需要调试时使用；调试完成后执行 `build-release.ps1`，清理 Debug/Profile 产物。
- 不删除 CMake 编译器检测工具、源码清单或构建配置来减少搜索结果；它们不是收银客户端。
- 修改后更新 `CHANGELOG.md`，及时清理临时测试文件及垃圾目录，客户端 API 与服务端字段、路径保持一一对应。
- 任务开始先读取统一路径登记表 `D:\HVIDEO\PROJECT_PATHS.md`。联调项目：收银端 `D:\HVIDEO\hvideo_cashier_flutter`；服务器 `D:\HVIDEO\Hvideo_server`；播放器 `D:\Hplayer\CHUANGWEI`；PAD 控制端 `D:\HVIDEO\Fultter_pad`；PAD 点歌端 `D:\HVIDEO\Fultter_pad_vod`。
