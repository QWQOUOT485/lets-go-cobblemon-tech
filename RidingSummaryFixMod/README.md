# RidingSummaryFixMod (`cobblemon-riding-summary-fix.jar`)

雙端 Fabric Mixin 修補模組（`environment: "*"`），修復 Cobblemon 1.8.4 在數據包定義空騎乘設定（`"riding": { "behaviours": {} }`）時導致的介面崩潰。

## 問題根因

Cobblemon 1.8.4 假設不可騎乘型態的 `RidingProperties.behaviours` 為 `null` 而非空 `Map`（`{}`）。
當整合包內資源／數據包（例如 `§eJoStar§c大集合§b1.8专用.zip` 的甲賀忍蛙 `Bond`/`Ash`/`Mega` 與花葉蒂 `Ange`）寫入 `"behaviours": {}` 時：

1. **寶可夢摘要介面（`StatWidget`）**：`getRideBehaviourIndex()` 執行 `coerceIn(0, behaviours.size - 1)` → `coerceIn(0, -1)` 拋出 `IllegalArgumentException: Cannot coerce value to an empty range: maximum -1 is less than minimum 0.` 閃退。
2. **摘要騎乘切換點擊（`StatWidget#mouseClicked`）**：對 `behaviours.size` 取餘數 `% 0` 拋出 `ArithmeticException`。
3. **圖鑑能力介面（`Pokedex StatsWidget`）**：對空列表呼叫 `get(0)` 拋出 `IndexOutOfBoundsException`。

## 修補機制

`RidingPropertiesMixin` 對 `com.cobblemon.mod.common.api.riding.RidingProperties` 實作三層防禦（不修改 Cobblemon 本體 JAR）：

- **`<init>(List, List, Map)` `@At("TAIL")`**：建構及網路解碼後立即將空 `Map` 正規化為 `null`。
- **`getBehaviours()` `@At("RETURN")`**：攔截 Gson 反射反序列化寫入的空 `Map`，正規化欄位並回傳 `null`。
- **`encode(RegistryFriendlyByteBuf)` `@At("HEAD")`**：伺服端透過網路同步物種資料給玩家前先將空 `Map` 正規化為 `null`，確保尚未更新的客戶端也受到保護。

## 建置

```powershell
powershell -ExecutionPolicy Bypass -File "D:\寶可夢工作\04_特效\RidingSummaryFixMod\build.ps1"
```

產物輸出至 `D:\寶可夢工作\05_成品區\cobblemon-riding-summary-fix.jar`。
