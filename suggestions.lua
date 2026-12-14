-- Optional PvP stat hints. Each archetype still chooses all five targets.
return {
    costume = {
        healer = {
            physical_defense=true, received_damage=true, critical_heal_bonus=true,
            resilience=true, critical_heal_rate=true,
        },
        mage = {
            received_damage=true, magic_defense_penetration=true,
            magic_critical_damage=true, magic_critical_rate=true,
        },
        melee = {
            backstab_melee_damage=true, melee_critical_damage=true, defense_penetration=true,
            received_damage=true, melee_critical_rate=true, physical_defense=true,
        },
        archer = {
            received_damage=true, ranged_attack=true, defense_penetration=true,
            ranged_critical_damage=true, ranged_critical_rate=true,
        },
        tank = {max_health=true, received_damage=true, resilience=true},
    },
    underwear = {
        healer = {
            physical_defense=true, resilience=true, received_ranged_damage=true,
            received_melee_damage=true, critical_heal_rate=true,
        },
        mage = {
            magic_defense_penetration=true, received_melee_damage=true,
            received_magic_damage=true, magic_critical_rate=true,
        },
        melee = {
            backstab_melee_damage=true, defense_penetration=true, received_magic_damage=true,
            received_melee_damage=true, melee_critical_rate=true,
        },
        archer = {
            backstab_ranged_damage=true, defense_penetration=true, ranged_skill_damage=true,
            received_melee_damage=true, ranged_critical_rate=true,
        },
        tank = {max_health=true, resilience=true, toughness=true},
    },
}
