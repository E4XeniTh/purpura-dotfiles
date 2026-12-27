-- purpura: while notifications are muted, the sounds that come with them play
-- to an output nobody hears - what chat and mail apps play, but for calls, and
-- the sounds any app marks as a notification's itself.
--
-- Moved rather than muted: WirePlumber remembers a stream's mute, so it'd
-- outlive the shell that set it. And a stream is moved before it's connected
-- to anything, so not even the start of a sound gets out.
--
-- The shell sets both settings (see NotificationMute.qml): whether they're
-- muted, and which apps those are. wireplumber.conf.d/50-purpura.conf loads this.

lutils = require ("linking-utils")
cutils = require ("common-utils")
log = Log.open_topic ("s-purpura")

SILENT_NODE = "purpura-silent"

-- What an app can be known by: the name it plays under, its program's, a
-- Flatpak's id.
NAMES = {
  "application.name",
  "application.id",
  "application.process.binary",
  "pipewire.access.portal.app_id",
  "node.name",
}

-- The name WebRTC plays a call under, whichever app the call's in.
CALL = "WEBRTC VoiceEngine"

muted = false
apps = {}

-- The output nobody hears. Apps do see it among theirs: a PulseAudio app waits
-- for its stream to reach an output it knows of, and would hang on a hidden one
-- (Audio/Sink/Internal) until unmuted.
--
-- It's only there while another output is. On its own it'd be the default, for a
-- moment each time WirePlumber starts too, and keep PipeWire from making its
-- Dummy Output.
silent_node = nil

outputs = ObjectManager {
  Interest {
    type = "node",
    Constraint { "media.class", "=", "Audio/Sink", type = "pw-global" },
    Constraint { "node.name", "!", SILENT_NODE, type = "pw-global" },
    Constraint { "node.name", "!", "auto_null", type = "pw-global" },
  }
}

outputs:connect ("objects-changed", function (om)
  if om:get_n_objects () == 0 then
    if silent_node then
      silent_node:deactivate (Feature.Proxy.BOUND)
      silent_node = nil
    end
  elseif not silent_node then
    silent_node = LocalNode ("adapter", {
      ["factory.name"] = "support.null-audio-sink",
      ["node.name"] = SILENT_NODE,
      ["node.description"] = "Muted notifications",
      ["media.class"] = "Audio/Sink",
      ["audio.position"] = "FL,FR",
      ["node.virtual"] = "true",
      ["priority.session"] = 0,
      ["priority.driver"] = 0,
    })
    silent_node:activate (Feature.Proxy.BOUND)
  end
end)

outputs:activate ()

-- However it's written: "Telegram Desktop" is telegram-desktop too.
function plain (name)
  return (name:lower ():gsub ("[%s%p]", ""))
end

function readSettings ()
  muted = Settings.get_boolean ("purpura.mute-notifications")
  apps = {}
  for _, name in ipairs (Settings.get_array ("purpura.notification-apps") or {}) do
    name = plain (name)
    if name ~= "" then
      apps [name] = true
    end
  end
end

function isSameProcess (a, b)
  if a ["client.id"] and a ["client.id"] == b ["client.id"] then
    return true
  end
  -- A Flatpak counts its processes from 1, each in a sandbox of its own.
  local pid = a ["application.process.id"]
  return pid ~= nil and pid == b ["application.process.id"] and
      a ["pipewire.access.portal.instance_id"] == b ["pipewire.access.portal.instance_id"]
end

-- Whether the process playing is recording too: it's in a call, then, and what
-- it plays can be that. (An app that plays its calls from another process than
-- its pings, as Discord does, has the pings muted during a call as well.)
function isInCall (om, props)
  for si in om:iterate {
    type = "SiLinkable",
    Constraint { "media.class", "=", "Stream/Input/Audio" },
  } do
    local other = si:get_associated_proxy ("node").properties
    -- Not one that only listens to an output, for a volume meter say.
    if not cutils.parseBool (other ["stream.monitor"]) and
        not cutils.parseBool (other ["stream.capture.sink"]) and
        isSameProcess (props, other) then
      return true
    end
  end
  return false
end

function isNotificationSound (om, props)
  local role = props ["media.role"]
  -- What PulseAudio apps call an "event".
  if role == "Notification" then
    return true
  end
  if role == "Communication" or props ["application.name"] == CALL then
    return false
  end
  for _, key in ipairs (NAMES) do
    if props [key] and apps [plain (props [key])] then
      return not isInCall (om, props)
    end
  end
  return false
end

SimpleEventHook {
  name = "linking/purpura-notification-mute",
  before = { "linking/find-defined-target",
             "linking/find-filter-target",
             "linking/find-media-role-target",
             "linking/find-default-target",
             "linking/find-best-target",
             "linking/prepare-link" },
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "select-target" },
    },
  },
  execute = function (event)
    local source, om, si, si_props, si_flags, target =
        lutils:unwrap_select_target_event (event)

    if not muted or target or
        si_props ["media.class"] ~= "Stream/Output/Audio" or
        cutils.parseBool (si_props ["item.node.encoded-only"]) then
      return
    end

    if not isNotificationSound (om, si:get_associated_proxy ("node").properties) then
      return
    end

    local silent = om:lookup {
      type = "SiLinkable",
      Constraint { "node.name", "=", SILENT_NODE },
    }
    if not silent then
      return
    end

    log:info (si, string.format ("%s (%s) is muted with notifications",
        tostring (si_props ["node.name"]), tostring (si_props ["node.id"])))

    -- As good as picked by hand: no filter (an equalizer, say) goes in between,
    -- which would play it to the default output after all.
    si_flags.has_defined_target = true
    si_flags.has_node_defined_target = false
    si_flags.can_passthrough = false
    event:set_data ("target", silent)
  end
}:register ()

-- What's playing already is moved too, there and back.
function settingsChanged ()
  readSettings ()
  local source = Plugin.find ("standard-event-source")
  if source then
    source:call ("schedule-rescan", "linking")
  end
end

readSettings ()
Settings.subscribe ("purpura.mute-notifications", settingsChanged)
Settings.subscribe ("purpura.notification-apps", settingsChanged)
