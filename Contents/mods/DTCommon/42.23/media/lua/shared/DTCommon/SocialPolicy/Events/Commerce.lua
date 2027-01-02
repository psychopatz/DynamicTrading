-- Owner: DTCommon  Domain: Commerce

local Events = {
    ["commercial_trade"] = {
        ["aliases"] = {
            "trade.completed",
        },
        ["approvalDelta"] = 1,
        ["code"] = 12577221,
        ["consolidationFamily"] = "dt:trade:routine",
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.05,
        ["domain"] = "Commerce",
        ["evidence"] = {
            ["classes"] = {
                "commerce",
                "cooperation",
            },
            ["relations"] = {
                ["explains"] = {
                    "trust",
                    "commercial_reliability",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "DynamicTrading",
        },
        ["familiarityDelta"] = 1,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = false,
            ["attenuation"] = 1,
            ["maxHops"] = 0,
        },
        ["id"] = "commercial_trade",
        ["maxConsolidatedApproval"] = 15,
        ["maxConsolidatedFamiliarity"] = 25,
        ["maxConsolidatedRespect"] = 5,
        ["observerPolicy"] = {
            ["allowWitnesses"] = false,
            ["maxObservers"] = 1,
        },
        ["owner"] = "DTCommon",
        ["permanent"] = false,
        ["personalityModulation"] = true,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 1,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["target"] = "WEAK",
            },
            ["target"] = "WEAK",
        },
        ["respectDelta"] = 0,
        ["retentionClass"] = "LONG",
        ["salience"] = 105,
        ["shareable"] = false,
        ["updateState"] = true,
    },
    ["trade.betrayal_or_hostile"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = -40,
        ["code"] = 14231749,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0,
        ["domain"] = "Commerce",
        ["evidence"] = {
            ["classes"] = {
                "commerce",
                "grievance",
                "betrayal",
                "hostility",
            },
            ["relations"] = {
                ["opens"] = {
                    "repair",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "DynamicTrading",
        },
        ["familiarityDelta"] = 4,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = true,
            ["attenuation"] = 0.6,
            ["maxHops"] = 2,
        },
        ["id"] = "trade.betrayal_or_hostile",
        ["maxAnchors"] = 16,
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
            ["maxObservers"] = 4,
        },
        ["owner"] = "DTCommon",
        ["permanent"] = true,
        ["personalityModulation"] = true,
        ["refStrength"] = "STRONG",
        ["references"] = {
            ["degradeOnPurge"] = "KEEP_HISTORICAL",
            ["maxActorRefs"] = 2,
            ["maxStrongRefs"] = 1,
            ["roles"] = {
                ["source"] = "WEAK",
                ["target"] = "STRONG",
            },
            ["source"] = "WEAK",
            ["target"] = "STRONG",
        },
        ["respectDelta"] = -25,
        ["retentionClass"] = "ANCHOR",
        ["salience"] = 215,
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = true,
    },
    ["trade.fair_high_value"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = 2,
        ["code"] = 24310261,
        ["consolidationFamily"] = "dt:trade:high_value",
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.03,
        ["domain"] = "Commerce",
        ["evidence"] = {
            ["classes"] = {
                "commerce",
                "fair_dealing",
            },
            ["relations"] = {
                ["explains"] = {
                    "trust",
                    "commercial_reliability",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "DynamicTrading",
        },
        ["familiarityDelta"] = 2,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = true,
            ["attenuation"] = 0.7,
            ["maxHops"] = 1,
        },
        ["id"] = "trade.fair_high_value",
        ["maxConsolidatedApproval"] = 25,
        ["maxConsolidatedFamiliarity"] = 25,
        ["maxConsolidatedRespect"] = 15,
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
            ["maxObservers"] = 2,
        },
        ["owner"] = "DTCommon",
        ["permanent"] = false,
        ["personalityModulation"] = true,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 2,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["source"] = "WEAK",
                ["target"] = "WEAK",
            },
            ["source"] = "WEAK",
            ["target"] = "WEAK",
        },
        ["respectDelta"] = 1,
        ["retentionClass"] = "LONG",
        ["salience"] = 145,
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = true,
    },
    ["trade.gift_or_favor"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = 4,
        ["code"] = 67370492,
        ["consolidationFamily"] = "dt:trade:favor",
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.02,
        ["domain"] = "Commerce",
        ["evidence"] = {
            ["classes"] = {
                "commerce",
                "assistance",
            },
            ["relations"] = {
                ["opens"] = {
                    "gratitude",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "DynamicTrading",
        },
        ["familiarityDelta"] = 2,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = true,
            ["attenuation"] = 0.7,
            ["maxHops"] = 1,
        },
        ["id"] = "trade.gift_or_favor",
        ["maxConsolidatedApproval"] = 35,
        ["maxConsolidatedFamiliarity"] = 20,
        ["maxConsolidatedRespect"] = 20,
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
            ["maxObservers"] = 2,
        },
        ["owner"] = "DTCommon",
        ["permanent"] = false,
        ["personalityModulation"] = true,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 2,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["source"] = "WEAK",
                ["target"] = "WEAK",
            },
            ["source"] = "WEAK",
            ["target"] = "WEAK",
        },
        ["respectDelta"] = 2,
        ["retentionClass"] = "LONG",
        ["salience"] = 170,
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = true,
    },
    ["trade.help_scarce_supply"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = 3,
        ["code"] = 45348519,
        ["consolidationFamily"] = "dt:trade:scarce_help",
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.02,
        ["domain"] = "Commerce",
        ["evidence"] = {
            ["classes"] = {
                "commerce",
                "assistance",
            },
            ["relations"] = {
                ["opens"] = {
                    "gratitude",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "DynamicTrading",
        },
        ["familiarityDelta"] = 2,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = true,
            ["attenuation"] = 0.7,
            ["maxHops"] = 1,
        },
        ["id"] = "trade.help_scarce_supply",
        ["maxConsolidatedApproval"] = 30,
        ["maxConsolidatedFamiliarity"] = 20,
        ["maxConsolidatedRespect"] = 20,
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
            ["maxObservers"] = 2,
        },
        ["owner"] = "DTCommon",
        ["permanent"] = false,
        ["personalityModulation"] = true,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 2,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["source"] = "WEAK",
                ["target"] = "WEAK",
            },
            ["source"] = "WEAK",
            ["target"] = "WEAK",
        },
        ["respectDelta"] = 2,
        ["retentionClass"] = "LONG",
        ["salience"] = 165,
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = true,
    },
    ["trade.price_grievance"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = -2,
        ["code"] = 11418548,
        ["consolidationFamily"] = "dt:trade:grievance",
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.5,
        ["domain"] = "Commerce",
        ["evidence"] = {
            ["classes"] = {
                "commerce",
                "grievance",
            },
            ["relations"] = {
                ["opens"] = {
                    "repair",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "DynamicTrading",
        },
        ["familiarityDelta"] = 1,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = false,
            ["attenuation"] = 1,
            ["maxHops"] = 0,
        },
        ["id"] = "trade.price_grievance",
        ["maxConsolidatedApproval"] = 20,
        ["maxConsolidatedRespect"] = 15,
        ["observerPolicy"] = {
            ["allowWitnesses"] = false,
            ["maxObservers"] = 1,
        },
        ["owner"] = "DTCommon",
        ["permanent"] = false,
        ["personalityModulation"] = true,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "DROP",
            ["maxActorRefs"] = 1,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["target"] = "WEAK",
            },
            ["target"] = "WEAK",
        },
        ["respectDelta"] = -1,
        ["retentionClass"] = "SHORT",
        ["salience"] = 120,
        ["shareable"] = false,
        ["updateState"] = true,
    },
}

return Events
