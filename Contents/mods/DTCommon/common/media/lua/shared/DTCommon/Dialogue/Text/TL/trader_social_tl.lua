-- Tagalog (TL) overlay pack for DynamicTrading social Dialogue packs.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.RegisterOverlay("TL", {
    dt_open_trader_default = {
        "Magpapalitan ka ba, o dumadaan lang?",
        "May paninda ako kung may maayos kang kapalit.",
    },
    dt_open_trader_warm_ip = {
        "Buti nagkita ulit tayo. Gusto mo bang silipin ang dala ko?",
    },
    dt_open_trader_radio_default = {
        "Kopya, malinaw ka. Magte-trade ka ba?",
    },
    dt_open_guard_default = {
        "Nagbabantay lang ako. Gusto mong kausapin ang mangangalakal?",
    },
    dt_intro_trader_neutral = {
        "Sige {player}, ako si {npc}. Mabuting malaman kung sino ang kausap ko.",
    },
    ftrad_lead_neu = {
        "Kasama ako sa {spoken}. Nagdadala kami ng paninda sa mga daan.",
    },
    ftrad_repeat = {
        "Nasa {short} pa rin ako.",
    },
    dt_fw_trader_default = {
        "Ingat sa biyahe. Tawagin mo lang kami kung kailangan mo ng gamit.",
    },
    dt_open_trader_radio_weak = {
        "Kopya... *kssht*... sino ang nasa linyang ito?",
    },
    dt_trade_default = {
        "Sige, tingnan mo ang mga dala ko.",
    },
    dt_trade_radio_default = {
        "Hindi makapagpalitan sa radyo. Gusto mo bang puntahan kita?",
    },
    dt_watch_default = {
        "Tahimik pa naman dito. Mag-ingat ka lang sa labas.",
    },
    dt_occ_trader_live = {
        "Ako ang mangangalakal - ako ang bahala sa bilihan at palitan.",
    },
    dt_occ_guard_live = {
        "Bantay lang ako rito para walang magtangkang gumawa ng gulo.",
    },
    dt_rumor_quiet = {
        "Matatag pa naman ang presyo sa ngayon.",
    },
    dt_news_default = {
        "Balita sa daan {slot.gossip_time}, may {slot.gossip_summary} daw sa malapit.",
    },
    dt_squad_greet_trader = {
        "Tuloy. Piliin mo kung sino ang gusto mong kausapin.",
    },
    dt_insult_live = {
        "Kapag nagpatuloy ka nang ganyan, dodoblehin ko ang presyo.",
    },
})
