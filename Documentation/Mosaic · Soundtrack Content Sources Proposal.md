# Mosaic · Soundtrack Content Sources Proposal

> 状态：第一版已实现；本文保留作为能力边界和后续迭代提案。
>
> 目标：让 Soundtrack picker 使用 MusicKit / Apple Music API 能公开获得的个性化、
> 目录、电台和资料库资源，但不把 Mosaic 扩张成另一个 Music 应用。
>
> 分页与路由基础见
> [`Mosaic · Soundtrack Picker Pagination Proposal.md`](./Mosaic%20%C2%B7%20Soundtrack%20Picker%20Pagination%20Proposal.md)。

## 结论

**可以做到资源层面的广覆盖，不能也不应该追求 Music.app 四个页面的一比一复刻。**

公开接口足以支持：

- 个性化推荐、最近播放、Heavy Rotation；
- 目录搜索、排行榜、类型筛选；
- 个人电台、直播电台、最近电台和电台类型；
- 用户资料库的 Albums / Songs / Playlists / Recently Added；
- 在 Mosaic 内使用 `ApplicationMusicPlayer` 播放 Song / Album / Playlist / Station。

公开接口没有提供 Music.app Home / New 页完整的模块顺序、hero、运营编排和推荐页面快照。
Mosaic 应消费相同的公开资源类型，重新组织成“尽快选到适合工作的声音”的轻量入口。

## 对四个来源的可行性判断

| 来源 | 可行性 | Mosaic 可用资源 | 明确边界 |
| --- | --- | --- | --- |
| For You（对应 Home） | 高 | Mosaic Recent、personal recommendations、recently played、heavy rotation | 无法获得 Music.app 完整页面编排；个性化 feed 可能为空或因账号状态失败 |
| Discover（对应 New） | 中 | charts、genre charts、catalog search、Apple curated playlists | 没有公开的“New 页面”聚合接口，不应把 charts 冒充最新发行 |
| Radio | 中高 | personal station、recent stations、live radio、station genres、station search | 需要新增 Station 绑定，并单独处理直播 transport；节目单和运营页面不做 |
| Library | 高 | recently added、albums、songs、playlists、library search | 本地导入但无 catalog 对应的内容不一定能稳定解析播放；继续做 playable 校验 |

当前代码已经有这条路线的一部分基础：catalog search 请求 Album / Playlist / Song，Library
分页请求 Albums / Songs，personal recommendations 只取其中的 Mix playlists。缺的主要不是 MusicKit
接入本身，而是更一般的 feed 模型、Station kind，以及针对不同来源的加载和 transport 语义。

## 推荐的 Mosaic 信息架构

picker 保留一个全局搜索框，下面使用四个固定宽度的来源切换项：

```text
┌──────────────────────────────────────────────────────┐
│ Search Apple Music                                   │
│                                                      │
│  For You     Discover     Radio     Library          │
├──────────────────────────────────────────────────────┤
│ 当前来源的固定长度 shelves                           │
│                                                      │
│ SECTION                                      See all │
│ item                                                › │
│ item                                                › │
│ item                                                › │
└──────────────────────────────────────────────────────┘
```

这里的四项只是内容来源，不是四个完整子应用：

- 每页只有少量固定长度 shelf。
- 每个 shelf 的 `See all` 才进入单一 cursor 的连续列表。
- 点击可播放资源仍然立即绑定并播放；Done 只关闭 sheet。
- Album / Playlist 可以进入 tracks；Station 直接播放，不增加 station 详情浏览器。
- 不预加载未选中的另外三个来源。

这套结构也解决当前 Albums / Songs / Mix 串在一个无限列表中的分页冲突。

## 1. For You

For You 应是默认入口，也是最 Mosaic 的一页。建议按以下优先级显示：

### Resume in Mosaic

来源：现有 `soundtrack-recents.json`。

- 本地立即显示，不等待网络。
- 只表达“最近在 Mosaic 绑定过什么”，与 Apple Music 的播放历史语义分开。
- 仍保持最多 8 条。

### Recently Played

来源：`MusicRecentlyPlayedRequest` 或 `/v1/me/recent/played`。

- 可以包含 Album / Playlist / Station；最近歌曲可走 recently played tracks。
- 首屏只取少量容器，避免变成历史浏览器。
- 与 Mosaic Recent 精确 ID 去重，不进行标题模糊去重。

### Made for You

来源：`MusicPersonalRecommendationsRequest`。

- 使用 Apple 返回的 recommendation title / reason，不自己伪造推荐理由。
- 展示推荐中的 Playlist / Album / Station。
- 当前 `Mix` 应迁入这里；Mix 是 personalized playlist，不是与 Album / Song 并列的
  媒体类型。
- 缓存应尊重 recommendation 的 `nextRefreshDate`，而不是每次打开都强刷。

### Heavy Rotation

来源：`/v1/me/history/heavy-rotation`。

- 适合“开始工作时快速续上熟悉内容”。
- 作为 recommendation 为空时的可靠补位，但不要在后台无限翻页。

For You 中某个 feed 为空时直接省略该 shelf；不能让一个空或失败的 feed 阻塞整页。

## 2. Discover

不建议使用 `New` 这个名字。公开接口能可靠提供的是“流行与发现”，不等价于 Music.app
的完整新品运营页。

建议 shelves：

- Top Playlists
- Top Albums
- Top Songs
- Browse by Genre

来源：`MusicCatalogChartsRequest` / catalog charts、catalog genres 和 catalog search。

规则：

- 使用当前用户 storefront 和受支持的语言；不要写死 `us`。
- charts 明确标为 `Top` / `Popular`，不要标为 `New Releases`。
- genre 只是筛选 charts 或进入 scoped list，不在 picker 内建立完整 genre 门户。
- Apple curator / editorial notes 可作为元数据使用，但不复制 Music.app 的 hero 和布局。
- 不接 Apple Music Feed；为一个轻量 picker 建立全量 catalog ingestion 不符合 Mosaic 范围。

如果后续发现一个公开且稳定的 new-release endpoint，再增加 `New releases` shelf；在此之前
不从 release date 猜测并冒充 Apple 的编辑推荐。

## 3. Radio

Radio 有正式公开资源，不必抓 Music.app 页面。建议 shelves：

### Personal Station

来源：Apple Music API 的 current user personal station。

- 一张主卡即可，不做 hero carousel。
- 如果用户没有可用 personal station，则省略并继续显示其他 sections。

### Recently Played Stations

来源：`/v1/me/recent/radio-stations`。

- 最符合 Mosaic 的快速恢复场景。
- 独立 cursor，只在 `See all` 页面分页。

### Live Radio

来源：catalog stations 的 `filter[featured]=apple-music-live-radio`。

- 展示 Apple 返回的直播站，不硬编码 station ID。
- 明确标识 `LIVE`。

### Stations by Genre

来源：catalog station genres 及其 stations relationship。

- 首屏只显示少量 genres；选择 genre 后进入 station list。
- 不加入 radio shows、主持人页、节目单或回放浏览。

### Station 对现有模型的影响

需要新增 `RoomSoundtrack.Kind.station`，但它仍然只是应用级 soundtrack 绑定，不是 tile。

公开 MusicKit 的 `Station` 实现 `PlayableMusicItem`，可使用
`ApplicationMusicPlayer.Queue(for: [station])`。正式接入前必须在目标 macOS 版本和真实账号上
验证以下三类：

- personal station；
- track-based catalog station；
- live radio stream。

Transport 必须按实际能力降级：

- Live：隐藏 scrubber 和时长，显示 `LIVE`；按真实 queue 能力决定是否显示 skip。
- 非直播 Station：只有 duration 有效时才显示 scrubber；不要假设 seek 一定可用。
- 标题跟随 player 的 current entry，副标题保留 station 名。
- Station load 失败沿用 picker 原位错误，不把 Music.app 拉到前台。

## 4. Library

建议 shelves：

- Recently Added
- Playlists
- Albums
- Songs

这会取代当前 Library 语境里的 `Albums / Songs / Mix`：

- Mix 移到 For You / Made for You。
- Playlists 恢复为完整资料库类型，而不是只保留名字含 Mix / Replay 的子集。
- Artists 可以作为未来的查找维度，但 Artist 本身不是 soundtrack 绑定，不进入第一版。

继续使用已经在本机验证过的 `MusicDataRequest` library endpoints 与 cursor；不要重新引入会
abort 的 `MusicLibraryRequest.sort(by:)`。Album / Song / Playlist 的 resolve 和 playback 路径可以复用。

对无 catalog 映射、无 `playParams` 或 resolve 失败的 library item：

- 可以显示，但在点击时明确报告不可播放；或在验证后选择禁用。
- 不把“存在于资料库”等同于“ApplicationMusicPlayer 一定可播”。

## Search

搜索是跨来源的逃生舱，不应要求用户先猜 tab。

第一版建议：

- catalog search 请求 Album / Playlist / Song / Station；
- 使用 Top Results + kind groups；
- query 非空时替换当前来源内容，清空后恢复之前的 tab、selection 和 scroll offset；
- 搜索分组需要更多结果时，进入 `(query, kind)` scoped list，各自持有 cursor；
- Library 内暂不改变全局搜索语义，若以后增加 library-only search，必须显示明确的 scope，
  不能悄悄改变同一个输入框的含义。

不加入 Artist / Music Video / Radio Show 结果：它们会把 picker 推向通用媒体浏览器，但不能直接
满足“绑定一个工作配乐”的主任务。

## 数据与加载模型

当前 `SoundtrackBrowse` 把媒体 kind 当成 browse destination；扩展后需要把两者分开：

```swift
enum SoundtrackDestination: Equatable {
  case forYou
  case discover
  case radio
  case library
}

enum SoundtrackFeed: Hashable {
  case mosaicRecent
  case recentlyPlayed
  case recommendations
  case heavyRotation
  case chartAlbums
  case chartSongs
  case chartPlaylists
  case personalStation
  case recentStations
  case liveStations
  case stationGenre(String)
  case recentlyAdded
  case libraryAlbums
  case librarySongs
  case libraryPlaylists
}
```

每个 feed 独立持有：

- items；
- next cursor；
- initial / next-page loading state；
- retryable error；
- refresh policy。

加载顺序：

1. 立即渲染 Mosaic Recent 与现有 cache。
2. 只请求当前 destination 的首屏 feeds。
3. 各 shelf 独立完成和失败，先到先显示。
4. Overview 不加载下一页；`See all` 后只分页当前 feed。
5. 切 tab 复用 session cache；提供显式 refresh，而不是每次切换都重载。

## 能力与空态

picker 不应把“已授权”视为所有能力都可用。至少区分：

- MusicAuthorization 状态；
- `MusicSubscription.canPlayCatalogContent`；
- `MusicSubscription.hasCloudLibraryEnabled`；
- privacy acknowledgement required；
- 当前 storefront；
- personalized history / recommendation 为空。

建议按 shelf 降级：

- 不能播放 catalog：Discover / Radio 保留说明但禁用播放，Library 仍按实际可播放性展示。
- 没有 cloud library：Library 显示明确空态，For You / Discover / Radio 不被一起清空。
- recommendations 为空：隐藏 Made for You，继续显示 Recent / Heavy Rotation。
- 单一 endpoint 失败：该 shelf 显示 Retry，不覆盖整页。

## 分阶段建议

### Phase 0 · Source capability spike

先做无 UI 或 DEBUG-only 的能力矩阵，不改产品形态：

- recommendations / recently played / heavy rotation；
- charts（Albums / Songs / Playlists）与 storefront；
- full library playlists；
- personal / recent / live / genre stations；
- Station 三种形态的 `ApplicationMusicPlayer` queue 和 transport state。

记录每个请求的资源类型、cursor、空响应、错误和真实可播放结果。Mosaic 已经遇到过 library sort
abort 与 playlist queue 差异，不能只根据类型签名推断运行时行为。

### Phase 1 · For You + Library

- 使用现有三种可播放 kind。
- Mix 迁到 Made for You。
- 加入 Recently Played、Heavy Rotation 和完整 Library Playlists。
- 落地 overview / `See all` 分页模型。

这是产品价值最高、风险最低的一批。

### Phase 2 · Radio

- 在 spike 通过后增加 `.station`。
- 加 Personal / Recent / Live / Genre stations。
- 为直播态调整 transport 与测试。

### Phase 3 · Discover

- 加 charts、genre filter 和 catalog search paging。
- 评估实际内容质量后决定是否保留四个来源，避免为了 tab 对称填充低价值 shelves。

## 验收标准

- 打开 picker 立即看到 Mosaic Recent，不等待四个来源全部请求完成。
- 切换来源只加载当前来源；返回时恢复位置且不重复首屏请求。
- Mix 出现在 For You，而完整 Playlists 出现在 Library。
- Home-style feed 为空或失败时，其他 shelf 仍可用。
- Discover 的内容明确标注为 charts / popular，不宣称等同 Music 的 New。
- Radio 只展示服务端返回的 stations；不硬编码 live station ID。
- Live Station 没有可 seek 的假 scrubber，也没有虚假的时长。
- Search 能找到 Song / Album / Playlist / Station，并按 kind 独立分页。
- 所有绑定仍写入 app-level soundtrack；Room switch 不换歌，不出现 music tile。

## Non-goals

- 复刻 Music.app 的 Home / New / Radio 页面和运营模块顺序；
- 使用私有 Music.app endpoint、抓 HTML 或读取 Music.app UI；
- 音乐视频、歌词、artist portal、radio show / schedule；
- 编辑资料库、收藏、评分或创建 playlist；
- 自研推荐算法；
- Apple Music Feed 全量 catalog ingestion；
- 新增 music / radio tile；
- 把播放器切回 Music.app 或 `SystemMusicPlayer`。

## Apple 公开能力参考

- [MusicKit framework](https://developer.apple.com/documentation/musickit)
- [Apple Music API](https://developer.apple.com/documentation/applemusicapi/)
- [MusicPersonalRecommendationsRequest](https://developer.apple.com/documentation/musickit/musicpersonalrecommendationsrequest)
- [MusicRecentlyPlayedRequest](https://developer.apple.com/documentation/musickit/musicrecentlyplayedrequest)
- [Get Heavy Rotation Content](https://developer.apple.com/documentation/applemusicapi/get-heavy-rotation-content)
- [MusicCatalogChartsRequest](https://developer.apple.com/documentation/musickit/musiccatalogchartsrequest)
- [Apple Music Stations](https://developer.apple.com/documentation/applemusicapi/apple-music-stations)
- [Get the Apple Music Live Radio Stations](https://developer.apple.com/documentation/applemusicapi/get-the-apple-music-live-radio-stations)
- [Get Recently Played Stations](https://developer.apple.com/documentation/applemusicapi/get-recently-played-stations)
- [Get All Library Songs](https://developer.apple.com/documentation/applemusicapi/get-all-library-songs)
- [Get All Library Playlists](https://developer.apple.com/documentation/applemusicapi/get-all-library-playlists)
