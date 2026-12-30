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
    dt_ops_settlement_camp = {
        "Palitan muna ng gamit ang lakad dito - malaking tulong ang pagkain, tubig, at gamot.",
    },
    dt_ops_settlement_post = {
        "Maayos na ang takbo ng palitan dito. Tuloy-tuloy lang ang dating ng mga suplay.",
    },
    dt_ops_settlement_hub = {
        "Malaki na ang galawan ng kalakal dito - laging may dumadaang karaban.",
    },
    dt_ops_caravan_large_crew = {
        "Maganda ang takbo ng biyahe - may mga dagdag akong kasama para magbuhat at magbantay.",
    },
    dt_ops_caravan_growing_crew = {
        "Unti-unting lumalago. May dagdag nang kasama sa pagbuhat ng paninda.",
    },
    dt_ops_caravan_equipped_solo = {
        "Mag-isa pa rin ako, pero malaking tulong ang mga bag na ipinagpalit mo.",
    },
    dt_ops_caravan_needs_pack = {
        "Kung ano lang ang kaya kong buhatin sa ngayon. Kung may matibay kang bag, bibilhin ko iyan.",
    },
    dt_ops_caravan_needs_cooler = {
        "Ayos na ang mga bag ko, cooler na lang ang kulang para makapagdala ng sariwang pagkain.",
    },
    dt_ops_default = {
        "Tuloy-tuloy lang ang ikot ng paninda sa daan.",
    },
    dt_ex_player_buy = {
        "Kukunin ko ang {trade.buy_summary} - heto ang ${trade.net_abs}.",
    },
    dt_ex_player_sell = {
        "May dala akong {trade.sell_summary} kung bumibili ka.",
    },
    dt_ex_player_barter_even = {
        "Palit na lang tayo ng {trade.sell_summary} para sa {trade.buy_summary}?",
    },
    dt_ex_trader_buy_ok = {
        "Sa iyo na iyan. Salamat sa maayos na usapan.",
    },
    dt_ex_trader_sell_ok = {
        "Kaya kong ibenta iyan - heto ang ${trade.net_abs}.",
    },
    dt_ex_trader_bag_equipped = {
        "Matibay itong bag - isusuot ko na agad para mas marami akong mabuhat.",
    },
    dt_ex_trader_cooler = {
        "May maayos na cooler na rin - makakapagdala na ako ng sariwang pagkain.",
    },
    dt_ref_player_no_cash = {
        "Kulang ang pera mo ng ${trade.shortfall} - magdagdag ka ng item para makipagpalitan.",
    },
    dt_ref_trader_no_cash = {
        "May ${trade.trader_cash} lang ako ngayon - pumili ka ng kapalit sa paninda ko o palagpasin muna ang kulang.",
    },
    dt_ref_trader_overweight = {
        "Puno na ang bag ko - bumili ka muna o magbenta ng mas malaking bag.",
    },
    dt_ref_overstocked = {
        "Marami na akong ganyan ngayon - hindi na kasya sa dala ko.",
    },
    dt_ref_suggest_specialist = {
        "Hindi ko linya iyan - subukan mo sa {trade.suggested_specialist}.",
    },
    dt_ref_hostile_cutoff = {
        "Sarado na ang kalakalan para sa iyo. Humingi ka muna ng tawad o magpakita ng kabutihan.",
    },
    dt_ref_rotten_disgust = {
        "Kadiri - ilayo mo yang bulok sa mesa ko bago bumaho lahat ng paninda ko!",
    },
    dt_act_insult_fed_up = {
        "Tama na - sarado na ang bag ko para sa iyo hanggang hindi ka humihingi ng tawad.",
    },
    dt_act_apology_calm = {
        "Sige, tanggap ko na. Panatilihin nating maayos ang usapan.",
    },
    dt_act_flirt_reciprocated = {
        "Aba - pinakamagandang alok na narinig ko ngayong linggo, at hindi pa nga bukas ang bag ko.",
    },
    dt_act_comfort_grateful = {
        "Salamat sa sinabi mo... nakakapagod din talaga ang mahabang biyahe.",
    },
    dt_act_joke_happy = {
        "Haha! Kailangan ko yan - nakakalungkot dumaan sa mga patay na bayan.",
    },
    dt_dem_fav_grateful = {
        "Hindi ko pa nakakalimutan ang tulong mo - bibigyan kita ng pinakamagandang presyo ngayon.",
    },
    dt_dem_fav_flirty = {
        "Uy - paborito kong mukha sa buong ruta. Tingnan mo kung ano ang itinabi ko para sa'yo.",
    },
    dt_gift_bag_upgrade = {
        "Ibinibigay mo sa akin itong bag? Maraming salamat - isusuot ko na agad!",
    },
    dt_gift_rotten_backfire = {
        "Bulok na basura ang ibinibigay mo? Huwag mo akong insultuhin!",
    },
    dt_ex_trader_buy_grateful = {
        "Sa'yo na lahat - masaya akong matulungan ka pagkatapos ng kabaitan mo sa akin.",
    },
    dt_ops_grateful = {
        "Mas maayos ang lakad ko ngayon dahil sa tulong ng mga tulad mo.",
    },
    dt_ops_vulnerable = {
        "Mabigat ang biyahe nitong mga nakaraang araw... sinisikap lang naming makaraos.",
    },
    dt_open_trader_grateful_ip = {
        "Uy - may utang na loob pa ako sa tulong mo. Bukas ang bag ko at aayusin ko ang presyo para sa'yo.",
    },
    dt_open_trader_flirty_ip = {
        "Uy, nandito ka na naman para pasiglahin ang maalikabok na biyahe. Tingnan mo kung ano ang itinabi ko.",
    },
    dt_open_trader_proud_ip = {
        "Magaganda ang nakuha ko sa huling lakad - halika at tingnan mo ang paninda.",
    },
    dt_open_trader_afraid_ip = {
        "Hinaan natin at bilisan - mainit ang daan kanina pagpasok namin.",
    },
    dt_open_trader_sad_ip = {
        "Mabigat ang linggo sa daan... pasensya na, bukas pa rin ang bag ko kung may kailangan ka.",
    },
    dt_open_trader_suspicious_ip = {
        "Teka lang - ipakita mo kamay mo habang nag-uusap tayo ng presyo.",
    },
    dt_open_trader_angry_ip = {
        "Swerte mo nga at binubuksan ko pa itong bag. Sabihin mo na bibilhin mo at huwag mo akong subukan.",
    },
    dt_fw_trader_grateful = {
        "Salamat ulit sa tulong mo sa daan. Kaway ka lang kapag may kailangan ka.",
    },
    dt_fw_trader_flirty = {
        "Huwag ka maging estranghero ha - aabangan kita sa susunod kong ikot.",
    },
    dt_fw_trader_afraid = {
        "Bilisan mo at magtago sa gilid - masyadong tahimik ang paligid.",
    },
    dt_fw_trader_angry = {
        "Dalhin mo sa iba yang pera mo. Tapos na tayo.",
    },
    dt_news_afraid = {
        "Umiwas ka sa malaking kalsada - masama ang kutob ko sa mga balitang narinig namin.",
    },
    dt_rumor_proud_quiet = {
        "Tahimik ang presyo ngayon - salamat sa mga tulad naming nagpapaikot ng suplay.",
    },
    dt_rumor_suspicious_quiet = {
        "Matatag ang presyo - bakit, may balak ka bang ibentang kahina-hinala?",
    },
    dt_trade_live_grateful = {
        "Para sa'yo? Bukas na bukas ang bag ko - pili ka lang.",
    },
    dt_trade_live_flirty = {
        "Lapit ka konti at tingnan mo kung ano ang itinabi ko para sa'yo.",
    },
    dt_trade_live_suspicious = {
        "Mata lang ang gamitin, huwag kamay - sabihin mo kung ano bibilhin mo.",
    },
    dt_trade_live_afraid = {
        "Bilisan natin - ayokong nakabukas nang matagal ang bag sa labas.",
    },
    dt_pt_deal_grateful = {
        "Salamat talaga sa patas na palitan - balik ka lang kahit kailan.",
    },
    dt_pt_deal_proud = {
        "Ganyan ang maayos na kalakalan. May kailangan ka pa ba sa bag?",
    },
    dt_pt_deal_sad = {
        "Salamat... bawat patas na palitan ay malaking tulong para makaraos pa ng isang araw.",
    },
    dt_ay_flirty = {
        "Interesado ka agad sa akin? Sige - magtanong ka lang.",
    },
    dt_idp_suspicious = {
        "Hinay-hinay lang - sabihin mo muna kung sino kasama mo bago ka magtanong ng pangalan.",
    },
    dt_rv_quote_waived = {
        "Dahil kilala naman natin isa't isa, dadaan ako sa pwesto mo - mga {dist}m mula sa daan ko, ETA {eta}. Walang minimum na bilihin. Papuntahin mo na ba ako?",
    },
    dt_rv_quote_strike = {
        "Sinayang mo biyahe ko noon. Mga {dist}m pa ako, ETA {eta} - kung lalakad ako diyan, siguraduhin mong hindi bababa sa ${quota} ang kalakalan o palitan natin. Deal ba?",
    },
    dt_rv_quote_cautious_night = {
        "Madilim ang daan ngayon - mga {dist}m ang layo ko, ETA {eta}. Siguraduhing ligtas ang lugar at kahit ${quota} man lang sa kalakalan o palitan. Ayos ba?",
    },
    dt_rv_quote_cautious_storm = {
        "Masama ang panahon para lumihis - mga {dist}m ang layo, ETA {eta}. Kahit ${quota} sa kalakalan o palitan at bilisan natin. Papupuntahin mo ba ako?",
    },
    dt_rv_quote_route_bound = {
        "Maantala ang ruta ko kung lilihis ako - mga {dist}m, ETA {eta}. Kaya mo bang mag-${quota} man lang sa kalakalan o palitan?",
    },
    dt_rv_quote_friendly = {
        "Masaya akong dumaan diyan - mga {dist}m ang layo, ETA {eta}. Basta kahit ${quota} sa bili, benta, o palitan para sulit ang lakad. Deal?",
    },
    dt_rv_quote_default = {
        "Puwede akong dumaan diyan - mga {dist}m mula sa ruta ko, ETA {eta}. Basta kahit ${quota} sa kalakalan o palitan para sulit ang lakad. Gusto mo bang pumunta ako?",
    },
    dt_rv_refuse_hostile = {
        "Hindi mangyayari. Lumayo ka at huwag ka na tumawag sa linya ko.",
    },
    dt_rv_refuse_negative = {
        "Hindi maganda ang samahan natin para lumihis ako ng ruta para sa'yo. Mag-ayos muna tayo kapag nagkita tayo sa bayan.",
    },
    dt_rv_refuse_cooldown = {
        "Sinayang mo lakad ng grupo ko noong nakaraan. Hanapin mo kami sa daan kung talagang makikipagkalakalan ka.",
    },
    dt_rv_refuse_distrust = {
        "Usap-usapan sa daan na sinasayang mo oras ng mga mangangalakal. Hindi ako lilihis ng ruta para sa'yo.",
    },
    dt_rv_refuse_too_far = {
        "Masyado kang malayo sa ruta namin ngayon. Tumawag ka ulit kapag mas malapit na kami.",
    },
    dt_rv_refuse_busy = {
        "May pinupuntahan akong ibang kliyente ngayon - tawag ka ulit pagkatapos nito.",
    },
    dt_rv_refuse_already = {
        "Papunta na ako diyan - maghintay ka lang at tingnan ang mapa mo.",
    },
    dt_rv_refuse_low_trust = {
        "Hindi pa kita lubos na kilala para lumihis ng kalsada papunta sa bakuran mo. Magkita muna tayo sa bayan.",
    },
    dt_rv_refuse_default = {
        "Hindi ako makakadaan diyan ngayon - magkita na lang tayo sa daan.",
    },
    dt_rv_accept_waived = {
        "Copy - papunta na ako sa pwesto mo ngayon (~{dist}m, ETA {eta}). Ihanda mo lang radyo mo.",
    },
    dt_rv_accept_quota = {
        "Deal - papunta na ako sa pwesto mo (~{dist}m, ETA {eta}). Tandaan ang napagkasunduang ${quota} sa kalakalan o palitan pagdating ko.",
    },
    dt_rv_accept_default = {
        "Copy - papunta na ako diyan ngayon. Bantayan mo ang mapa.",
    },
    dt_rv_decline_warm = {
        "Walang problema - magkita na lang tayo sa daan kapag handa ka na.",
    },
    dt_rv_decline_aversive = {
        "Mas mabuti pa - tipid sa lakad.",
    },
    dt_rv_decline_default = {
        "Ayos lang - tutuloy na lang ako sa ruta ko. Tawag ka lang kung magbago isip mo.",
    },
    dt_rv_arrival_waived = {
        "Nakarating na ako sa pwesto mo. Buksan natin ang bag at tingnan kung ano kailangan mo.",
    },
    dt_rv_arrival_quota = {
        "Nandito na ako. Abutin natin kahit ${quota} sa kalakalan o palitan gaya ng usapan para sulit ang lakad.",
    },
    dt_rv_arrival_default = {
        "Nandito na ako - makipagkalakalan na tayo habang tahimik pa ang daan.",
    },
    dt_rv_prog_generous = {
        "${fulfilled} sa isang lakad? Sulit na sulit ang biyahe - hindi ko makakalimutan ang ganyang trato.",
    },
    dt_rv_prog_fulfilled = {
        "Maayos na usapan - sapat na ang ${fulfilled} para sa biyahe ko. Salamat sa patas na kalakalan.",
    },
    dt_rv_prog_partial = {
        "Magandang simula - kulang pa ng mga ${remaining} sa napagkasunduang halaga ng kalakalan.",
    },
    dt_rv_prog_shortfall = {
        "Nakipagpalit ka nga nang kaunti, pero hindi umabot sa ${quota} na pinagkasunduan natin. Sa susunod gawin mong sulit ang lakad.",
    },
    dt_rv_prog_wasted = {
        "Pinapunta mo ako dito para sa wala? Huwag ka na umasang sasagot pa ako sa susunod.",
    },
    dt_rv_prog_default = {
        "Salamat sa kalakalan - ingat ka sa daan.",
    },
    dt_rv_quote_kin = {
        "Para sa'yo, {listener.vocative}? Dadaan ako diyan - mga {dist}m ang layo, ETA {eta}, walang minimum. Sabihin mo lang.",
    },
    dt_rv_quote_warm = {
        "Laging masaya makipagkalakalan sa'yo - mga {dist}m ang layo, ETA {eta}. Kahit ${quota} sa kalakalan o palitan at dadaan ako.",
    },
    dt_rv_quote_aversive = {
        "Mga {dist}m ang layo ko, ETA {eta}. Kung lalakad ako diyan, hindi bababa sa ${quota} ang galaw natin. Oo o hindi?",
    },
    dt_rv_refuse_kin = {
        "Pasensya na, {listener.vocative} - hindi talaga ako makakaliwas sa ruta ngayon. Magkita tayo kapag mas malapit na ako.",
    },
    dt_rv_refuse_warm = {
        "Gusto ko sanang dumaan ngayon, kaibigan, pero abala ako sa lakad na ito. Subukan mo ulit mamaya.",
    },
    dt_rv_refuse_aversive = {
        "Hindi. Hindi ako magpapakapagod pumunta para sa'yo.",
    },
    dt_rv_accept_kin = {
        "Papunta na ako, {listener.vocative} (~{dist}m, ETA {eta}). Maghintay ka lang.",
    },
    dt_rv_accept_warm = {
        "Ayos - papunta na ako ngayon (~{dist}m, ETA {eta}). Targetin natin ang kahit ${quota} sa kalakalan o palitan pagdating ko.",
    },
    dt_rv_accept_aversive = {
        "Sige - lalakad na ako (~{dist}m, ETA {eta}). Ihanda mo ang kahit ${quota} na palitan at huwag mo sayangin oras ko.",
    },
    dt_rv_decline_kin = {
        "Walang problema, {listener.vocative} - tawag ka lang kapag may kailangan ka.",
    },
    dt_rv_arrival_kin = {
        "Nakarating nang ligtas, {listener.vocative}. Buksan natin ang bag at tingnan kung ano kailangan mo.",
    },
    dt_rv_arrival_warm = {
        "Ayos makita ka nang personal - abutin natin ang kahit ${quota} sa kalakalan o palitan para sulit ang biyahe.",
    },
    dt_rv_arrival_aversive = {
        "Naglakad ako nang malayo, kaya bilisan natin - kahit ${quota} sa kalakalan o palitan gaya ng usapan.",
    },
    dt_rv_prog_kin = {
        "${fulfilled} sa isang lakad, {listener.vocative}? Maaasahan ka talaga - tawag ka lang kahit kailan.",
    },
    dt_rv_prog_fulfilled_warm = {
        "Laging maayos makipagkalakalan sa'yo - sobra pa ang ${fulfilled} para sa biyahe ko.",
    },
    dt_rv_prog_aversive = {
        "Quits na tayo sa ngayon. Huwag mo akong bigyan ng dahilan magsisi sa susunod.",
    },
    dt_gift_bag_upgrade = {
        "Teka - binibigay mo sa akin itong bag?! Isusuot ko na agad - paborito na kitang suki.",
        "Libreng bag na ganito katibay? Malaking tulong ito sa dala ko. Hindi ko ito makakalimutan.",
    },
    dt_gift_cooler_upgrade = {
        "Maayos na cooler, libre?! Makakapagdala na ako ng sariwang pagkain sa daan - salamat!",
    },
    dt_gift_quirk = {
        "Teka - paano mo nalaman na matagal ko nang gusto ito? Pinasaya mo ang buong linggo ko.",
    },
    dt_gift_peace_accepted = {
        "Sige... maayos na pambawi iyan. Quits na tayo - bukas na ulit ang paninda ko.",
        "Sige - mas matimbang ang gawa kaysa salita rito. Kalimutan na ang nangyari, mag-trade na tayo.",
    },
    dt_gift_peace_insufficient = {
        "Magandang simula iyan, pero kulang pa bago ko makalimutan ang nangyari kanina.",
    },
    dt_gift_preferred = {
        "Napakabait mo naman - sakto ito sa kailangan ko. Bibigyan kita ng magandang presyo sa susunod.",
    },
    dt_gift_useful = {
        "Salamat - bihira na ang makakita ng maayos na tao sa daan.",
        "Salamat sa bigay mo - malaking tulong ito.",
    },
    dt_gift_rotten_backfire = {
        "Seryoso ka bang nagbibigay ng bulok na basura bilang regalo?! Itago mo iyan at umalis ka!",
        "Bulok na gamit?! Huwag mo akong bastusin nang ganyan - bawiin mo iyan ngayon din.",
    },
    dt_gift_junk_backfire = {
        "Anong gagawin ko sa sirang basura? Itago mo iyan sa sarili mo.",
    },
    dt_gift_suspicious = {
        "Hmph. Ano ang kapalit nito? Hindi nito mabubura lahat, pero tatanggapin ko.",
    },
    dt_gift_default = {
        "Salamat - bihira na ang nagbibigay nang libre sa Knox Country.",
    },
    dt_sqa_in_stock_default = {
        "Oo, may dala akong {market.items} ngayon.",
    },
    dt_sqa_out_default = {
        "Ubos na ang {market.query} ngayon - {market.referral}",
    },
    dt_sqa_browse_default = {
        "Heto ang mga dala ko ngayon: {market.items}.",
    },
    dt_hs_hold_ok_default = {
        "Sige - itatabi ko ang {market.item} hanggang magkita tayo.",
    },
    dt_hs_source_ok_default = {
        "Copy - hahanapin ko ang {market.item} sa susunod kong hinto at tatawagan kita sa radyo.",
    },
    dt_hs_default = {
        "Sabihin mo lang kung anong gamit ang gusto mong ipatabi o ipahanap.",
    },
    dt_fin_opsec_default = {
        "Hindi ako nagbabanggit ng dala kong pera sa radyo - mag-usap tayo nang personal.",
    },
    dt_fin_open_default = {
        "May dala akong mga ${market.cash} na pera at mga {market.room} pang puwang sa bag.",
    },
    dt_fin_default = {
        "Sapat pa ang pera at espasyo ko para sa maayos na palitan.",
    },
    dt_ad_radio_general_default = {
        "Bukas ang kalakalan malapit sa {ad.place} - may dala akong {ad.items}. Tawag lang kung magpapalitan.",
    },
    dt_ad_bark_default = {
        "Bagong paninda dito: {ad.items} - lapit lang kung gusto mong makipag-trade!",
    },
    dt_ad_callback_default = {
        "Copy - narinig mo ba ang anunsyo ko sa radyo? May dala pa akong {ad.items} ngayon.",
    },
    dt_ad_deals_default = {
        "Pinakamagandang paninda ko ngayon ay {ad.items}.",
    },
})
