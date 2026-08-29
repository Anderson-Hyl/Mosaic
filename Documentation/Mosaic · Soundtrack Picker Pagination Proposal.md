# Mosaic · Soundtrack Picker Pagination Proposal

> 状态：核心路由与分页模型已实现；本文保留作为验收和后续迭代记录。
>
> 范围：Soundtrack picker 的 Albums / Songs / Mix 浏览与分页。配乐仍是应用属性；
> 不增加 music tile，不改变 MusicKit 播放和持久化边界。

## 结论

推荐把当前的「三类完整结果串在一个列表中」改成两层：

1. **All Music 概览**：Recent + Albums / Songs / Mix 的固定长度预览；概览不追加下一页。
2. **单类型列表**：从 `See all` 进入 Albums、Songs 或 Mix；只有这一层进行连续分页。

搜索继续跨三种类型，并按类型分组。它不复用资料库的分页 cursor。

这不是为了恢复一个常驻分段控件，而是让一个滚动容器在任一时刻只承担一个分页序列。

## 当前问题

三个数据源各自有独立 cursor：

```text
Albums cursor A0 → A1 → A2 ...
Songs  cursor S0 → S1 → S2 ...
Mix    cursor M0 → M1 → M2 ...
```

当前 UI 却把它们拼成一个纵向数组：

```text
Recent
Albums page 1
More albums
Songs page 1
More songs
Mix page 1
More mixes
```

`More albums` 一进入可见区域就自动请求 A1，并把新 Album 行插在 Songs 之前。结果是：

- Songs / Mix 会被不断向下推；Albums 足够多时，用户必须先翻完 Albums 才能到 Songs。
- 列表底部没有唯一的“下一页”；实际存在三个互不相关的下一页。
- 加载发生在视口上方或中间时，文档高度和滚动目标不断变化，容易读成跳动或失去位置。
- 某一类型的分页失败会影响整个列表的状态表达；当前失败还会结束该 section 的 cursor，无法原位重试。
- 现有分页测试只覆盖单一 Albums section，没有覆盖前一 section 持续增长时后续 section 的可达性。

因此，继续调整触发阈值、spinner 或 `More …` 文案只能缓和表象，不能建立正确的分页语义。

## 推荐信息架构

### 1. All Music 概览

概览用于发现和快速重播，不做无限增长：

```text
┌────────────────────────────────────────────┐
│ Search Apple Music                         │
├────────────────────────────────────────────┤
│ RECENT                                     │
│  Recently played item                      │
│  Recently played item                      │
│                                            │
│ ALBUMS                                     │
│  Album preview                             │
│  Album preview                             │
│  Album preview                             │
│  Album preview                             │
│  See all albums                         ›  │
│                                            │
│ SONGS                                      │
│  Song preview                              │
│  …                                         │
│  See all songs                          ›  │
│                                            │
│ MIX                                        │
│  Mix preview                               │
│  …                                         │
│  See all mixes                          ›  │
└────────────────────────────────────────────┘
```

建议规则：

- Recent 保持现有最多 8 条、混合 kind 的行为，不分页。
- 每个资料库 section 展示前 4 条；首批接口仍取 10 条并全部缓存，因此进入 `See all`
  时可以立即显示，不需要再次请求。
- 只在 section 有超过预览数量或存在 `next` cursor 时显示 `See all`。
- 概览中禁止因为滚动而请求下一页；其高度在首批加载完成后保持稳定。
- Recent 与预览只按 `(kind, id)` 做确定性去重；不按标题和艺人做模糊去重。
- 每个 section 独立显示 skeleton、空态或失败 + Retry。一个 section 失败不隐藏另外两个。

### 2. 单类型列表

选择 `See all albums` 后，复用现有列表和 scroll view，进入只含 Albums 的页面：

```text
All music / Albums

Album 1
Album 2
…
Album 10
Loading more albums…
```

这一层才启用接近底部自动分页：

- 一次只允许 active section 的一个请求。
- 在距离末尾约 3–4 行时预取；新增结果只追加在当前列表底部。
- 请求期间在底部追加 2–3 条 skeleton，不遮盖已有内容。
- 请求失败时保留 cursor，底部改为 `Couldn’t load more · Retry`；失败不等于到达末页。
- 空页、无新增 ID 或服务端没有 `next` 时才进入 end state。
- 返回概览时恢复之前的 selection 与 scroll offset。

Albums / Mix 的某一行仍可进入现有 record / tracks 页面。导航层级变为：

```text
All music → Albums → Album tracks
All music → Mix    → Playlist tracks
```

Escape / Left 每次只退一级；从 All Music 再执行 Escape 才关闭 sheet。

### 3. 搜索

搜索维持当前产品方向：一次检索 Apple Music，结果按 Albums / Songs / Mix 分组。

- 输入搜索词后，当前 browse route 暂存并切到 Search results。
- 清空搜索词后回到原 route、selection 和 scroll offset。
- 第一版不为搜索结果接入资料库 cursor，也不因某个搜索分组触底而加载另一类结果。
- 如果未来搜索接口需要分页，应让用户进入某个搜索分组的 `See all`，并使用
  `(query, kind)` 自己的 cursor；不能复用 library browse session。

## 状态模型建议

现有 `SoundtrackBrowseSession` 已经按 section 缓存 items 和 cursor，可以继续使用，
但需要把“没有下一页”和“下一页请求失败”区分开。

```swift
enum SoundtrackPickerRoute: Equatable {
  case overview
  case section(SoundtrackBrowse)
  case record(parent: SoundtrackBrowse?, pick: SoundtrackPick)
}

enum NextPageState: Equatable {
  case idle(cursor: String)
  case loading(cursor: String)
  case failed(cursor: String, message: String)
  case end
}
```

关键不变量：

- Overview 的 item 数量不因 next-page 请求而变化。
- `route == .section(x)` 时，只能请求 `x` 的下一页。
- 网络错误不能丢失 cursor。
- Search、library browse 和 record tracks 使用彼此独立的 loading state。

不建议把 `pagingSections: Set` 继续作为唯一状态，因为它只能表达“正在加载”，无法区分
尚未加载、失败可重试和确实结束。

## 与当前实现的映射

可以复用：

- `SoundtrackBrowseStore` 的跨 picker 缓存。
- `SoundtrackBrowseSession` 的 per-section items / cursor 和 ID 去重。
- `SoundtrackResultListView`、row、keyboard selection、artwork cache。
- 现有 record / tracks 页面及 breadcrumb 视觉。
- 三个 section 首批并发加载。

需要调整：

1. `buildItems()` 拆成 overview、section、search 三种 builder。
2. Overview 把 `.more(section)` 改成不触发分页的 `.seeAll(section)`。
3. `onReveal` 只在 `.section(activeSection)` 路由下触发 next-page sentinel。
4. breadcrumb 从单个 `openedRecord` 提升为 route；保存各 route 的 selection / scroll offset。
5. pagination error 保留 cursor，并提供 Retry；不要在 catch 中调用 `finish(section)`。
6. 初始加载状态从全局 pill 细分为 section-local 状态行。

MusicCatalogClient 的三个 endpoint、10 条 page size、Mix fallback 和播放逻辑都不需要改变。

## 分阶段落地

### P0：先止住意外连翻

在正式改成两层前，可以先取消 Overview 中 `.more` 行的 reveal 自动加载，只允许点击。
这能立刻避免“滚到这里就自己展开”，但点击后仍会把后续 section 推远，所以只适合作为短期修补。

### P1：概览 + 单类型分页

- 引入 route。
- Overview 固定预览 + `See all`。
- scoped section 复用缓存并独立分页。
- 返回时恢复位置。

### P2：错误和加载状态完善

- section-local skeleton / empty / retry。
- next-page failed state 保留 cursor。
- 增加 VoiceOver label 和键盘导航测试。

## 验收标准

- 即使 Albums 有 100 页，用户也能在不请求 Albums 第 2 页的情况下到达 Songs 和 Mix。
- Overview 首批加载完成后，纯滚动不会发出任何 next-page 请求。
- `See all albums` 首屏使用已缓存的 10 条，只请求 Albums 的后续 cursor。
- 下一页追加时，当前 selection 和可见首行不跳动。
- 同一个 cursor 不会并发请求两次。
- 下一页失败后显示 Retry；重试使用原 cursor，成功后继续追加。
- 返回 Overview 恢复原 selection 和 scroll offset。
- 搜索仍跨三类分组；清空搜索恢复进入搜索前的 route 和位置。
- 进入 Album / Mix tracks 后，Left / Escape 按层级返回。

## 未推荐的替代方案

### 常驻 Albums / Songs / Mix 分段控件

它能让分页天然隔离，实现也直接，但会要求用户先选类型，削弱 Recent 和跨类型发现；搜索还要回答
“搜索当前段还是全部”的额外问题。若产品最终更偏资料库管理而非快速挑一首歌，可以再考虑。

### 在统一列表底部同时加载三类下一页

三个 endpoint 没有共同 cursor 或统一排序。每次触底并发请求三页会增加请求量，也无法定义稳定的
跨类型顺序；仍然会让各 section 在列表中间增长，因此不建议。

### 只把自动分页改成显式 More

它能消除意外请求，却没有消除“Albums 展开会把 Songs / Mix 推远”的结构问题，只适合作为 P0。
