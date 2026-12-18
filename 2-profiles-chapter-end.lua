local Device = require("device")
local Event = require("ui/event")
local NetworkMgr = require("ui/network/manager")
local PluginLoader = require("pluginloader")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local userpatch = require("userpatch")
local _ = require("gettext")

local FIRE_MODE = "leave"
local TOC_DEPTH = 1
local MIN_CHAPTER_PAGES = 3
local MAX_STEP = 2
local ENSURE_WIFI = true
local WIFI_TIMEOUT_SECONDS = 30
local WIFI_GRACE_SECONDS = 30
local WIFI_RETRY_SECONDS = 600
local SLEEP_SYNC_SECONDS = 10

local EVENT_NAME = "ChapterEnd"
local LOG_PREFIX = "ChapterEnd:"
local WIFI_POLL_SECONDS = 0.5

local wifi = {
    session = nil,
    disabling = false,
    failed_at = nil,
}

local function unschedule(task)
    if task then
        UIManager:unschedule(task)
    end
end

local function dismissNetworkMessage()
    local widget = UIManager:getTopmostVisibleWidget()
    if widget and widget.tag == "NetworkMgr" then
        UIManager:close(widget)
    end
end

local function restoreWifiWasOn(session)
    NetworkMgr.wifi_was_on = session.wifi_was_remembered
    if session.wifi_was_remembered then
        G_reader_settings:makeTrue("wifi_was_on")
    else
        G_reader_settings:makeFalse("wifi_was_on")
    end
end

local function broadcastChapterEnd()
    dismissNetworkMessage()
    UIManager:broadcastEvent(Event:new(EVENT_NAME))
end

local function connectionSettled()
    return NetworkMgr:isWifiOn() and NetworkMgr:isConnected()
        and not NetworkMgr.pending_connection and not NetworkMgr.pending_connectivity_check
end

local function canRestoreInBackground()
    return Device:hasWifiRestore() and type(NetworkMgr.restoreWifiAsync) == "function"
end

local function canHoldSleep()
    return canRestoreInBackground() and Device:canSuspend() and not Device:isKindle()
        and type(Device.rescheduleSuspend) == "function"
end

local function closeWidgetsAbove(widget)
    local top = UIManager:getTopmostVisibleWidget()
    while top and top ~= widget and UIManager:isWidgetShown(widget) do
        UIManager:close(top)
        local next_top = UIManager:getTopmostVisibleWidget()
        if next_top == top then
            break
        end
        top = next_top
    end
end

function wifi:cancel(reason)
    local session = self.session
    if not session then
        return
    end
    unschedule(session.timeout_task)
    unschedule(session.poll_task)
    unschedule(session.off_task)
    if session.pending > 0 then
        logger.dbg(LOG_PREFIX, "dropping", session.pending, "pending fire(s):", reason)
    else
        logger.dbg(LOG_PREFIX, "cancelling Wi-Fi restore:", reason)
    end
    self.session = nil
    if session.sleeping then
        self:endSleep(session)
    end
end

function wifi:holdSleep(session)
    UIManager:unschedule(Device.suspend)
    if not session.sleeping then
        session.sleeping = true
        session.screensaver = UIManager:getTopmostVisibleWidget()
        local ui = require("apps/reader/readerui").instance
        if ui then
            session.ui = ui
            session.ui_was_always_active = ui.is_always_active
            ui.is_always_active = true
        end
    end
    logger.dbg(LOG_PREFIX, "device is going to sleep, syncing first")
    unschedule(session.timeout_task)
    UIManager:scheduleIn(WIFI_TIMEOUT_SECONDS, session.timeout_task)
    self:restoreInBackground(session)
end

function wifi.releaseSleep(_, session)
    unschedule(session.sleep_task)
    session.sleep_task = nil
    if session.ui then
        session.ui.is_always_active = session.ui_was_always_active
        session.ui = nil
    end
    session.sleeping = false
end

function wifi:endSleep(session)
    local screensaver = session.screensaver
    self:releaseSleep(session)
    if not Device.screen_saver_mode then
        return
    end
    if screensaver then
        closeWidgetsAbove(screensaver)
    end
    if NetworkMgr:isWifiOn() then
        self.disabling = true
        NetworkMgr:disableWifi(function()
            self.disabling = false
        end)
    end
    restoreWifiWasOn(session)
    logger.dbg(LOG_PREFIX, "going back to sleep")
    Device:rescheduleSuspend()
end

function wifi:finishSleep(session, delay)
    session.sleep_task = function()
        if self.session ~= session then
            return
        end
        self.session = nil
        self:endSleep(session)
    end
    UIManager:scheduleIn(delay, session.sleep_task)
end

function wifi:scheduleRestore()
    local session = self.session
    if session.wifi_was_on then
        self.session = nil
        return
    end
    unschedule(session.off_task)
    session.off_task = function()
        if self.session ~= session then
            return
        end
        self.session = nil
        if NetworkMgr:isWifiOn() then
            logger.dbg(LOG_PREFIX, "grace window over, turning Wi-Fi off")
            self.disabling = true
            NetworkMgr:disableWifi(function()
                self.disabling = false
            end)
        end
        restoreWifiWasOn(session)
    end
    UIManager:scheduleIn(WIFI_GRACE_SECONDS, session.off_task)
end

function wifi:connectDone(session, connected)
    if self.session ~= session or not session.connecting then
        return
    end
    session.connecting = false
    unschedule(session.timeout_task)
    unschedule(session.poll_task)
    if not connected then
        self:connectFailed(session)
        return
    end
    self.failed_at = nil
    self:broadcastPending(session)
    if session.sleeping then
        self:finishSleep(session, SLEEP_SYNC_SECONDS)
    else
        self:scheduleRestore()
    end
end

function wifi:connectFailed(session)
    logger.warn(LOG_PREFIX, "could not connect to Wi-Fi, skipping", session.pending,
        "fire(s) and not trying again for", WIFI_RETRY_SECONDS, "seconds")
    session.pending = 0
    self.failed_at = os.time()
    if session.checking then
        NetworkMgr:unscheduleConnectivityCheck()
    end
    if session.info then
        UIManager:close(session.info)
    end
    if session.sleeping then
        self:finishSleep(session, 0)
        return
    end
    self.session = nil
    if not session.wifi_was_on then
        if NetworkMgr:isWifiOn() then
            self.disabling = true
            NetworkMgr:disableWifi(function()
                self.disabling = false
            end)
        end
        restoreWifiWasOn(session)
    end
    NetworkMgr:queryNetworkState()
end

function wifi:recentlyFailed()
    return self.failed_at ~= nil and os.time() - self.failed_at < WIFI_RETRY_SECONDS
end

function wifi.broadcastPending(_, session)
    local pending = session.pending
    session.pending = 0
    for _ = 1, pending do
        broadcastChapterEnd()
    end
end

function wifi:fire()
    if not ENSURE_WIFI or not Device:hasWifiToggle() then
        broadcastChapterEnd()
        return
    end

    local session = self.session
    if session then
        if session.connecting then
            session.pending = session.pending + 1
        else
            broadcastChapterEnd()
            self:scheduleRestore()
        end
        return
    end

    local wifi_was_on = NetworkMgr:isWifiOn() and true or false
    if wifi_was_on and connectionSettled() then
        broadcastChapterEnd()
        return
    end

    if self:recentlyFailed() then
        logger.dbg(LOG_PREFIX, "Wi-Fi failed to connect recently, skipping")
        return
    end

    session = {
        wifi_was_on = wifi_was_on,
        wifi_was_remembered = NetworkMgr.wifi_was_on and true or false,
        connecting = true,
        pending = 1,
    }
    self.session = session
    session.timeout_task = function()
        self:connectDone(session, false)
    end
    UIManager:scheduleIn(WIFI_TIMEOUT_SECONDS, session.timeout_task)

    if Device.screen_saver_mode and canHoldSleep() then
        self:holdSleep(session)
    elseif canRestoreInBackground() then
        self:restoreInBackground(session)
    else
        self:connectInForeground(session)
    end
end

function wifi:restoreInBackground(session)
    unschedule(session.poll_task)
    session.saw_wifi = false
    if NetworkMgr:isWifiOn() or NetworkMgr.pending_connection or NetworkMgr.pending_connectivity_check then
        logger.dbg(LOG_PREFIX, "Wi-Fi is already connecting, waiting for it before firing")
    else
        logger.dbg(LOG_PREFIX, "restoring Wi-Fi in the background before firing")
        NetworkMgr:restoreWifiAsync()
        NetworkMgr:scheduleConnectivityCheck()
        session.checking = true
    end
    session.poll_task = function()
        if self.session ~= session or not session.connecting then
            return
        end
        local wifi_on = NetworkMgr:isWifiOn()
        if wifi_on then
            session.saw_wifi = true
        end
        if wifi_on and connectionSettled() and NetworkMgr:isOnline() then
            self:connectDone(session, true)
        elseif session.saw_wifi and not wifi_on and not NetworkMgr.pending_connection then
            logger.dbg(LOG_PREFIX, "Wi-Fi gave up on connecting")
            self:connectDone(session, false)
        else
            UIManager:scheduleIn(WIFI_POLL_SECONDS, session.poll_task)
        end
    end
    UIManager:scheduleIn(WIFI_POLL_SECONDS, session.poll_task)
end

function wifi:connectInForeground(session)
    logger.dbg(LOG_PREFIX, "connecting to Wi-Fi before firing")
    local result = NetworkMgr:turnOnWifiAndWaitForConnection(function()
        self:connectDone(session, true)
    end)
    if result == false then
        self:connectDone(session, false)
    elseif type(result) == "table" and session.connecting then
        session.info = result
    end
end

function wifi:onSuspend()
    local session = self.session
    if session and session.connecting and canHoldSleep() then
        unschedule(session.poll_task)
        unschedule(session.timeout_task)
        UIManager:nextTick(function()
            if self.session == session and session.connecting then
                self:holdSleep(session)
            end
        end)
        return
    end
    self:cancel("device is suspending")
    if session and not session.wifi_was_on then
        restoreWifiWasOn(session)
    end
end

function wifi:onResume()
    local session = self.session
    if not session or not session.sleeping then
        return
    end
    logger.dbg(LOG_PREFIX, "device woke up while syncing, carrying on")
    local fired = session.sleep_task ~= nil
    self:releaseSleep(session)
    if fired then
        self:scheduleRestore()
    end
end

function wifi:onNetworkConnected()
    self.failed_at = nil
end

function wifi:onNetworkDisconnecting()
    if not self.disabling and self.session and not self.session.connecting then
        self:cancel("Wi-Fi was turned off by the user")
    end
end

local ChapterEndDetector = WidgetContainer:extend{
    name = "chapterend",
}

function ChapterEndDetector:init()
    self.last_page = nil
    self.page_count = nil
    self.ticks = nil
    self.ticks_source = nil
    self.fired = {}
    self.jumping = false
    self:watchJumps()
end

local JUMP_METHODS = {
    "addCurrentLocationToStack",
    "onGotoLink",
    "onGoBackLink",
    "onGoForwardLink",
}

function ChapterEndDetector:watchJumps()
    local link = self.ui and self.ui.link
    if not link then
        return
    end
    local detector = self
    for _, method in ipairs(JUMP_METHODS) do
        local orig = link[method]
        if type(orig) == "function" then
            link[method] = function(...)
                detector:markJump()
                return orig(...)
            end
        end
    end
end

function ChapterEndDetector:markJump()
    if self.jumping then
        return
    end
    self.jumping = true
    UIManager:nextTick(function()
        self.jumping = false
    end)
end

function ChapterEndDetector:getTicks()
    local toc = self.ui.toc
    if not toc then
        return
    end
    local by_depth = toc:getTocTicks()
    if not by_depth then
        return
    end
    if self.ticks_source == by_depth then
        return self.ticks
    end

    local seen = {}
    local ticks = {}
    for depth, pages in pairs(by_depth) do
        if TOC_DEPTH == nil or depth <= TOC_DEPTH then
            for _, page in ipairs(pages) do
                if not seen[page] then
                    seen[page] = true
                    table.insert(ticks, page)
                end
            end
        end
    end
    table.sort(ticks)

    self.ticks_source = by_depth
    self.ticks = ticks
    return ticks
end

local function chapterIndex(ticks, page)
    local lo, hi = 1, #ticks
    local found = 0
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        if ticks[mid] <= page then
            found = mid
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    return found
end

function ChapterEndDetector:seed()
    self.fired = {}
    self.ticks = nil
    self.ticks_source = nil
    if not self.ui.document then
        self.last_page = nil
        self.page_count = nil
        return
    end
    self.page_count = self.ui.document:getPageCount()
    self.last_page = self.ui:getCurrentPage()
end

function ChapterEndDetector:onPageChanged(new_page)
    if type(new_page) ~= "number" or not self.ui.document then
        return
    end

    local page_count = self.ui.document:getPageCount()
    if page_count ~= self.page_count then
        self:seed()
        self.last_page = new_page
        return
    end

    local last_page = self.last_page
    if last_page == nil then
        self.last_page = new_page
        return
    end

    local delta = new_page - last_page
    if delta == 0 then
        return
    end
    self.last_page = new_page
    if self.jumping or delta < 0 or delta > MAX_STEP then
        return
    end

    local ticks = self:getTicks()
    if not ticks or #ticks == 0 then
        return
    end

    local chapter = chapterIndex(ticks, last_page)
    if chapter == 0 or chapter >= #ticks then
        return
    end

    local boundary = ticks[chapter + 1]
    local target = FIRE_MODE == "arrive" and boundary - 1 or boundary
    if last_page >= target or new_page < target then
        return
    end
    if boundary - ticks[chapter] < MIN_CHAPTER_PAGES then
        return
    end
    if self.fired[boundary] then
        return
    end
    self.fired[boundary] = true

    logger.dbg(LOG_PREFIX, "firing on page", last_page, "->", new_page,
        "from", self.ui.toc:getTocTitleByPage(last_page),
        "to", self.ui.toc:getTocTitleByPage(new_page))
    UIManager:tickAfterNext(function()
        wifi:fire()
    end)
end

function ChapterEndDetector:onPageUpdate(new_page)
    self:onPageChanged(new_page)
end

function ChapterEndDetector:onPosUpdate(_pos, new_page)
    self:onPageChanged(new_page)
end

function ChapterEndDetector:onReaderReady()
    self:seed()
end

function ChapterEndDetector:onDocumentRerendered()
    self:seed()
end

function ChapterEndDetector:onTocReset()
    self:seed()
end

function ChapterEndDetector:onSetDimensions()
    self.last_page = nil
end

function ChapterEndDetector:onChangeViewMode()
    self.last_page = nil
end

function ChapterEndDetector.onSuspend()
    wifi:onSuspend()
end

function ChapterEndDetector.onResume()
    wifi:onResume()
end

function ChapterEndDetector.onNetworkConnected()
    wifi:onNetworkConnected()
end

function ChapterEndDetector.onNetworkDisconnecting()
    wifi:onNetworkDisconnecting()
end

local function setupInstance(profiles)
    if profiles._chapter_end_patched then
        return
    end
    profiles._chapter_end_patched = true

    profiles:registerAutoExecTrigger({
        text = _("on chapter end"),
        event = EVENT_NAME,
    })

    local ui = profiles.ui
    if ui and ui.registerModule and not ui.chapterend then
        ui:registerModule("chapterend", ChapterEndDetector:new{
            ui = ui,
        })
    end
end

local warned_missing_api = false

userpatch.registerPatchPluginFunc("profiles", function(Profiles)
    if type(Profiles.registerAutoExecTrigger) ~= "function" then
        if not warned_missing_api then
            warned_missing_api = true
            logger.warn(LOG_PREFIX, "this KOReader build has no Profiles:registerAutoExecTrigger (needs v2026.07 or newer), patch is inactive")
        end
        return
    end
    local instance = PluginLoader.loaded_plugins and PluginLoader.loaded_plugins[Profiles.name]
    if instance then
        setupInstance(instance)
    end
end)
