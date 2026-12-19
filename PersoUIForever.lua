-- PersoUIForever.lua - v1
-- Masque la barre d'action 1 (re-affichee pour glisser-deposer, grimoire,
-- metiers, vehicule) et affiche/deplace le compteur de FPS sous la minimap.
-- Options en jeu : Options -> Interface -> Addons -> PersoUIForever.

local ADDON = "PersoUIForever"

local f = CreateFrame("Frame")
local bar
local fpsPositioned = false

-- =============================
-- Base de donnees (SavedVariables)
-- =============================
local defaults = {
    hideBar1  = true,   -- masquer la barre d'action 1
    showFps   = true,   -- afficher le compteur de FPS
    fpsX      = 0,      -- decalage X sous la minimap
    fpsY      = -18,     -- decalage Y sous la minimap
    moveSocial = false, -- deplacer le bouton Social (QuickJoinToastButton)
    socialX   = 0,       -- decalage X par rapport a sa position d'origine
    socialY   = 0,       -- decalage Y par rapport a sa position d'origine
    moveTot   = false,  -- deplacer la cible de cible (TargetFrameToT)
    hideHonorBg = true, -- masquer la barre d'honneur en champ de bataille
    moveBgWidget = true,  -- decaler le widget d'avancement du BG sous les barres
    bgRepUp    = true,   -- monter la barre de reputation a la place de la barre principale en BG
    totX      = 0,       -- decalage X de la cible de cible
    totY      = 0,       -- decalage Y de la cible de cible
    hideLeft  = true,    -- masquer MultiBarLeft (affichee au survol)
    hideRight = true,    -- masquer MultiBarRight (affichee au survol)
    hideBottomLeft  = true, -- masquer MultiBarBottomLeft (affichee au survol)
    hideBottomRight = true, -- masquer MultiBarBottomRight (affichee au survol)
    hideBar5  = true,    -- masquer MultiBar5 (affichee au survol)
    hideBar6  = true,    -- masquer MultiBar6 (affichee au survol)
    hideBar7  = true,    -- masquer MultiBar7 (affichee au survol)
    ccFix    = true,     -- fix des icones CC sur les nameplates
    ccScale  = 1.5,       -- echelle des icones CC
    ccGap    = 3,         -- ecart avec le badge de niveau
    ccWorldPvP = true,    -- fix CC des joueurs ennemis en monde ouvert (dark-164)
    stealthBar = true,   -- fix du paging de la barre 1 en furtif (voleur)
    darkBorders = true,  -- bordures des boutons en noir (dark mode)
}
local db

-- =============================
-- Logique : barre d'action 1
-- =============================
local function FindBar()
    return MainActionBar or _G["ActionBar1"]
end

local function CursorHoldsSomething()
    local ok, res = pcall(CursorHasSpell)
    if ok and res then return true end
    ok, res = pcall(CursorHasItem)
    if ok and res then return true end
    ok, res = pcall(CursorHasMacro)
    if ok and res then return true end
    ok, res = pcall(CursorHasMoney)
    if ok and res then return true end
    return false
end

local function InVehicleOrPossessed()
    local ok, res = pcall(UnitInVehicle, "player")
    if ok and res then return true end
    ok, res = pcall(UnitHasVehicleUI, "player")
    if ok and res then return true end
    ok, res = pcall(UnitControllingVehicle, "player")
    if ok and res then return true end
    return false
end

-- Le bouton "Quitter le vehicule" (MainMenuBarVehicleLeaveButton) est un
-- enfant de la barre 1 : il herite de son alpha et disparaitrait avec elle.
-- On le reloge sur UIParent pour qu'il reste visible (fin de trajet
-- griffon, arret anticipe), tout en gardant sa place a l'ecran.
local leaveBtnDetached = false
local leaveBtnVisible = false
local function DetachLeaveButton()
    if leaveBtnDetached or not bar then return end
    local btn = _G["MainMenuBarVehicleLeaveButton"]
    if not btn then return end
    local ok = pcall(function()
        -- 1) Memorise TOUTES ses ancres actuelles (position sauvegardee
        --    par le mode edition du jeu, deplacee par le joueur)
        local points = {}
        for i = 1, btn:GetNumPoints() do
            points[i] = { btn:GetPoint(i) }
        end

        -- 2) Le reloge sur UIParent (independant de l'alpha de la barre 1)
        btn:SetParent(UIParent)

        -- 3) Re-applique a l'identique ses ancres sauvegardees :
        --    il reste exactement la ou le mode edition l'a place
        btn:ClearAllPoints()
        for i, p in ipairs(points) do
            btn:SetPoint(p[1], p[2], p[3], p[4], p[5])
        end

        btn:SetAlpha(1)
        btn:Show()
    end)
    if ok then
        leaveBtnDetached = true
        -- Pretend qu'il est visible : la premiere passe de
        -- UpdateLeaveButton appliquera le masquage initial.
        leaveBtnVisible = true
        print("|cff00ff00[" .. ADDON .. "]|r Bouton Quitter le vehicule rendu autonome (position conservee).")
    end
end

-- Affiche le bouton Quitter le vehicule seulement pendant un trajet
-- (griffon/taxi) ou dans un vehicule. Sinon invisible + ignore la souris.
-- Methode par alpha : aucun Show/Hide protege, donc pas de taint en combat.
local function UpdateLeaveButton()
    if not leaveBtnDetached then return end
    local btn = _G["MainMenuBarVehicleLeaveButton"]
    if not btn then return end
    local inContext = InVehicleOrPossessed()
    if not inContext then
        local ok, res = pcall(UnitOnTaxi, "player")
        if ok and res then inContext = true end
    end
    if leaveBtnVisible == inContext then return end
    leaveBtnVisible = inContext
    btn:SetAlpha(inContext and 1 or 0)
    -- Echelle quasi nulle quand cache : plus de surface cliquable du tout
    -- (SetIgnoreMouse ne s'applique pas aux boutons securises)
    pcall(btn.SetScale, btn, inContext and 1 or 0.0001)
end

-- =============================
-- Logique : barres annexes (MultiBarLeft / MultiBarRight)
-- Masquees par defaut, affichees au survol de la souris ou quand le
-- curseur porte un skill/macro (pour pouvoir y deposer).
-- Alpha 0 : la barre reste "visible" pour la detection souris.
-- =============================
-- La souris est-elle sur la barre ou l'un de ses boutons ?
-- (les boutons enfants sont des regions souris distinctes : il faut
-- les tester individuellement, sinon la barre clignote)
local function IsMouseOverBar(fr, prefix)
    if fr:IsMouseOver() then return true end
    for i = 1, 12 do
        local btn = _G[prefix .. i]
        if btn and btn.IsMouseOver and btn:IsMouseOver() then
            return true
        end
    end
    return false
end

-- Configuration des barres d'action gerees au survol :
-- frame, prefixe de ses 12 boutons, cle d'option, et
-- vehicule = true pour la barre principale (skills de quete en vehicule)
local SIDE_BARS = {
    { frame = "MainActionBar",        buttons = "ActionButton",             key = "hideBar1",        vehicle = true },
    { frame = "MultiBarLeft",         buttons = "MultiBarLeftButton",       key = "hideLeft" },
    { frame = "MultiBarRight",        buttons = "MultiBarRightButton",      key = "hideRight" },
    { frame = "MultiBarBottomLeft",   buttons = "MultiBarBottomLeftButton", key = "hideBottomLeft" },
    { frame = "MultiBarBottomRight",  buttons = "MultiBarBottomRightButton", key = "hideBottomRight" },
    { frame = "MultiBar5",            buttons = "MultiBar5Button",          key = "hideBar5" },
    { frame = "MultiBar6",            buttons = "MultiBar6Button",          key = "hideBar6" },
    { frame = "MultiBar7",            buttons = "MultiBar7Button",          key = "hideBar7" },
}

-- Cache des alphas appliquees (optimisation dark-83) : SetAlpha
-- n'est appele QUE si la valeur cible change ; le cache stocke
-- aussi l'objet frame pour s'invalider si le client recree la
-- barre sous le meme nom
local barAlphaCache = {}

-- Applique l'etat des barres d'action.
-- ctx contient les tests partages (pickup, grimoire, metiers, vehicule),
-- calcules UNE fois par passage : le survol seul reste par barre.
local function UpdateSideBars(ctx)
    for _, entry in ipairs(SIDE_BARS) do
        local fr = _G[entry.frame]
        if not fr and entry.frame == "MainActionBar" then
            fr = FindBar()
        end
        if fr then
            local target
            if db[entry.key] then
                -- Masquee par defaut ; allume au survol (barre ou boutons),
                -- quand le curseur porte un skill/macro (pour deposer),
                -- ou quand le grimoire / les metiers sont ouverts ;
                -- la barre principale s'allume aussi en vehicule (quÃªte)
                local show = ctx.pickup
                    or IsMouseOverBar(fr, entry.buttons)
                    or ctx.spells or ctx.profs
                if entry.vehicle and ctx.vehicle then
                    show = true
                end
                target = show and 1 or 0
            else
                -- Option desactivee : barre toujours visible et neutre
                target = 1
            end
            -- OPTIMISATION : API appelee seulement si la valeur
            -- cible change (avant : ~8 SetAlpha/s meme a l'arret)
            local cached = barAlphaCache[entry.frame]
            if not cached or cached.alpha ~= target
                or cached.frame ~= fr then
                fr:SetAlpha(target)
                barAlphaCache[entry.frame] =
                    { alpha = target, frame = fr }
            end
        end
    end
end

-- =============================
-- Logique : compteur de FPS
-- =============================
local function ApplyFpsPosition()
    local fr = _G["FramerateFrame"]
    if not fr or not _G["Minimap"] then return end
    fr:ClearAllPoints()
    fr:SetPoint("TOP", Minimap, "BOTTOM", db.fpsX, db.fpsY)
    fpsPositioned = true
end

local function ApplyFpsVisibility()
    local fr = _G["FramerateFrame"]
    if not fr then return end
    if db.showFps then
        if fr.IsShown and not fr:IsShown() then
            pcall(fr.Show, fr)
        end
        -- OPTIMISATION : ancrage UNIQUE (le drapeau fpsPositioned
        -- est remis a false par les options quand la position
        -- change) - avant, ClearAllPoints+SetPoint tournaient a
        -- chaque tick, 10 fois par seconde
        if not fpsPositioned then
            ApplyFpsPosition()
        end
    else
        -- Option desactivee : on cache le compteur et on rend la main a Ctrl+R
        if fr.IsShown and fr:IsShown() then
            pcall(fr.Hide, fr)
        end
    end
end

-- =============================
-- Logique : bouton Social (QuickJoinToastButton)
-- =============================
-- On memorise sa position d'origine au premier acces,
-- puis on le decale selon les offsets choisis.
local socialOriginal = nil

local function ApplySocialPosition()
    local btn = _G["QuickJoinToastButton"]
    if not btn then return end

    -- Capture la position d'origine (une seule fois)
    if not socialOriginal then
        local point, relTo, relPoint, x, y = btn:GetPoint(1)
        if not point then return end
        socialOriginal = {
            point = point,
            relTo = relTo,
            relPoint = relPoint,
            x = x or 0,
            y = y or 0,
        }
    end

    if db.moveSocial then
        btn:ClearAllPoints()
        if socialOriginal.relTo then
            btn:SetPoint(socialOriginal.point, socialOriginal.relTo,
                socialOriginal.relPoint,
                socialOriginal.x + db.socialX,
                socialOriginal.y + db.socialY)
        else
            btn:SetPoint(socialOriginal.point, "UIParent",
                socialOriginal.point,
                socialOriginal.x + db.socialX,
                socialOriginal.y + db.socialY)
        end
    else
        -- Option desactivee : restaure la position d'origine
        btn:ClearAllPoints()
        if socialOriginal.relTo then
            btn:SetPoint(socialOriginal.point, socialOriginal.relTo,
                socialOriginal.relPoint, socialOriginal.x, socialOriginal.y)
        else
            btn:SetPoint(socialOriginal.point, "UIParent",
                socialOriginal.point, socialOriginal.x, socialOriginal.y)
        end
    end
end

-- =============================
-- Logique : barre d'honneur en champ de bataille
-- =============================
-- Bug du client Forever : en BG, une barre d'honneur "a la retail"
-- (0/5500) s'affiche dans MainStatusTrackingBarContainer alors qu'elle
-- n'existe pas sur ce serveur. On la masque en BG via ALPHA 0 : la
-- frame reste "affichee" pour le client, sa mise en page n'est PAS
-- relancee, donc la barre de reputation (SecondaryStatusTrackingBar
-- Container) garde sa place et NE PREND PAS celle de la barre
-- principale - contrairement a un vrai Hide. Complement : l'alpha
-- n'est pas protege, aucun ADDON_ACTION_BLOCKED possible en combat.
-- etat : false = barre visible, true = masquee
-- Une barre "VIVANTE" dans le container : un StatusBar VISIBLE et
-- avec un maximum de donnees > 0. Sert a detecter le container vide
-- (reliquat du client au sortir du BG : enfant barre present mais
-- cache ou sans donnees, donc invisible dans fstack)
local function StatusContainerHasLiveBar(fr, depth)
    if not fr or (depth or 0) > 3 then return false end
    local oks, isSB = pcall(fr.IsObjectType, fr, "StatusBar")
    if oks and isSB then
        local okv, vis = pcall(fr.IsVisible, fr)
        local okm, mn, mx = pcall(fr.GetMinMaxValues, fr)
        return okv and vis and okm
            and type(mx) == "number" and mx > 0
    end
    local okc, kids = pcall(function()
        return { fr:GetChildren() }
    end)
    if not okc or not kids then return false end
    for _, c in ipairs(kids) do
        if StatusContainerHasLiveBar(c, (depth or 0) + 1) then
            return true
        end
    end
    return false
end

local honorBarHidden = false
local function UpdateHonorBarHide()
    local fr = _G["MainStatusTrackingBarContainer"]
    if not fr then return end
    local hide = false
    if db.hideHonorBg then
        -- detection BG : type d'instance "pvp" (champ de bataille)
        local ok, instType = pcall(function()
            return select(2, IsInInstance())
        end)
        if ok and instType == "pvp" then
            hide = true
        else
            -- AU SORTIR DU BG (dark-108/109) : le client retire la
            -- barre d'honneur mais laisse le container VIDE visible
            -- (barre dark fantome sans interaction). Le test "aucun
            -- enfant" ne suffisait pas : l'enfant barre RESTE parfois
            -- present mais cache/vide (invisible dans fstack). On
            -- masque donc le container tant qu'aucune barre VIVANTE
            -- (StatusBar visible avec donnees) n'y est installee ;
            -- des que le client y remet la vraie barre XP, le container
            -- reapparait normalement
            if not StatusContainerHasLiveBar(fr, 0) then
                hide = true
            end
        end
    end
    -- REPRISE CONTINUE : le client REDEFINIT l'alpha de la barre a
    -- chaque mise a jour du widget (meme comportement que ses
    -- recolorations) - un SetAlpha unique au changement d'etat etait
    -- ECRASE. Pendant le BG on reapplique donc a CHAQUE passage (5 Hz,
    -- pcall, cout negligeable) ; hors BG on restaure une seule fois.
    -- ENABLEMOUSE(false) : l'alpha 0 garde la zone cliquable/survolable,
    -- on la retire aussi pour ne pas intercepter la souris.
    if hide then
        pcall(fr.SetAlpha, fr, 0)
        pcall(fr.EnableMouse, fr, false)
        honorBarHidden = true
    elseif honorBarHidden then
        pcall(fr.SetAlpha, fr, 1)
        pcall(fr.EnableMouse, fr, true)
        honorBarHidden = false
    end
end

-- =============================
-- Logique : widget d'avancement du BG (UIWidgetTopCenterContainerFrame)
-- =============================
-- En BG, la progression (score Alliance/Horde, fstack : UIWidgetTop
-- CenterContainerFrame.e8472540.LeftBar...) s'affiche dans le container
-- de widgets TOP-CENTER a une position FIXE qui ne tient PAS compte
-- des barres de statut (XP / honneur / reputation) affichees en dessous
-- de la minimap : avec une barre de reputation active, le widget
-- CHEVAUCHE la barre. Option : decaler le widget vers le bas d'un
-- nombre de px configurable ; ancres d'origine restaurees hors BG (ou
-- option desactivee). Reapplication a chaque passage : le client
-- replace ses widgets en continu (meme technique que le bouton Social).
local bgWidgetOriginal = nil
local bgWidgetApplied = false
local function ApplyBgWidgetPosition()
    local fr = _G["UIWidgetTopCenterContainerFrame"]
    if not fr then return end
    local ok, instType = pcall(function()
        return select(2, IsInInstance())
    end)
    local inBg = ok and instType == "pvp"
    local move = db.moveBgWidget and inBg
    -- capture des ancres d'origine (une seule fois)
    if not bgWidgetOriginal then
        local point, relTo, relPoint, x, y = fr:GetPoint(1)
        if not point then return end
        bgWidgetOriginal = {
            point = point, relTo = relTo, relPoint = relPoint,
            x = x or 0, y = y or 0,
        }
    end
    -- prudence : jamais toucher les ancres en combat ; la boucle 5 Hz
    -- reapplique des la fin du combat
    if InCombatLockdown() then return end
    if move then
        -- ALIGNEMENT AUTOMATIQUE (dark-105/106) : le widget est aligne
        -- AU MEME NIVEAU (Y) que la ligne de buffs - pas en dessous
        -- (retour utilisateur : "au meme niveau, un peu moins decalÃ©
        -- vers le bas")
        local buffs = _G["BuffFrame"]
        local okb2, bTop = pcall(function()
            return buffs and buffs:GetTop()
        end)
        -- hauteur (Y) de reference : le haut de la ligne de buffs,
        -- MAIS centrage horizontal sur UIPARENT (centre haut de
        -- l'ecran), PAS sur le container des buffs - l'ancrage sur
        -- BuffFrame centrait le widget sur la ligne de buffs et le
        -- faisait chevaucher les icones (retour utilisateur dark-106)
        local oku2, uiTop = pcall(function()
            return UIParent:GetTop()
        end)
        fr:ClearAllPoints()
        if buffs and okb2 and type(bTop) == "number"
            and oku2 and type(uiTop) == "number" then
            -- meme niveau vertical que la ligne de buffs, centre en
            -- haut de l'ecran
            local dy = uiTop - bTop
            fr:SetPoint("TOP", UIParent, "TOP", 0, -dy)
        elseif bgWidgetOriginal.relTo then
            fr:SetPoint(bgWidgetOriginal.point, bgWidgetOriginal.relTo,
                bgWidgetOriginal.relPoint,
                bgWidgetOriginal.x, bgWidgetOriginal.y)
        else
            fr:SetPoint(bgWidgetOriginal.point, "UIParent",
                bgWidgetOriginal.point,
                bgWidgetOriginal.x, bgWidgetOriginal.y)
        end
        bgWidgetApplied = true
    elseif bgWidgetApplied then
        fr:ClearAllPoints()
        if bgWidgetOriginal.relTo then
            fr:SetPoint(bgWidgetOriginal.point, bgWidgetOriginal.relTo,
                bgWidgetOriginal.relPoint,
                bgWidgetOriginal.x, bgWidgetOriginal.y)
        else
            fr:SetPoint(bgWidgetOriginal.point, "UIParent",
                bgWidgetOriginal.point,
                bgWidgetOriginal.x, bgWidgetOriginal.y)
        end
        bgWidgetApplied = false
    end
end

-- =============================
-- Logique : barre de reputation en BG (montee au niveau principal)
-- =============================
-- En BG, la barre d'honneur masquee libere l'emplacement de la barre
-- principale (MainStatusTrackingBarContainer, alpha 0). On y monte la
-- barre de reputation (SecondaryStatusTrackingBarContainer) : elle ne
-- descend PLUS sous la barre principale et ne chevauche plus le widget
-- d'avancement du BG. Condition : BG + barre d'honneur masquee (sinon
-- les deux barres se superposeraient). Ancres d'origine capturees et
-- restaurees hors BG (ou option desactivee). Reapplication a chaque
-- passage : le client replace ses barres en continu.
local repBarOriginal = nil
local repBarApplied = false
local function ApplyBgRepBarPosition()
    local sec = _G["SecondaryStatusTrackingBarContainer"]
    local main = _G["MainStatusTrackingBarContainer"]
    if not sec or not main then return end
    local ok, instType = pcall(function()
        return select(2, IsInInstance())
    end)
    local inBg = ok and instType == "pvp"
    -- uniquement si la barre d'honneur est masquee (emplacement libre)
    local move = db.bgRepUp and inBg and db.hideHonorBg
    if not repBarOriginal then
        local point, relTo, relPoint, x, y = sec:GetPoint(1)
        if not point then return end
        repBarOriginal = {
            point = point, relTo = relTo, relPoint = relPoint,
            x = x or 0, y = y or 0,
        }
    end
    -- garde anti-combat : la boucle reapplique des la fin du combat
    if InCombatLockdown() then return end
    if move then
        -- copie l'ancre de la barre principale (emplacement libre)
        local point, relTo, relPoint, x, y = main:GetPoint(1)
        if not point then return end
        sec:ClearAllPoints()
        if relTo then
            sec:SetPoint(point, relTo, relPoint, x, y)
        else
            sec:SetPoint(point, "UIParent", point, x, y)
        end
        repBarApplied = true
    elseif repBarApplied then
        sec:ClearAllPoints()
        if repBarOriginal.relTo then
            sec:SetPoint(repBarOriginal.point, repBarOriginal.relTo,
                repBarOriginal.relPoint,
                repBarOriginal.x, repBarOriginal.y)
        else
            sec:SetPoint(repBarOriginal.point, "UIParent",
                repBarOriginal.point,
                repBarOriginal.x, repBarOriginal.y)
        end
        repBarApplied = false
    end
end

-- =============================
-- Logique : cible de cible (TargetFrameToT)
-- =============================
-- Cette frame n'est ni modifiable ni deplacable via le mode edition
-- du client. On memorise ses ancres d'origine au premier acces, puis
-- on la decale selon les offsets choisis (meme technique que le
-- bouton Social). Reapplique a chaque passage du tick : le client
-- repositionne ses frames d'unite, notre position reprend
-- immediatement le dessus.
local totOriginal = nil

local function ApplyTotPosition()
    local fr = _G["TargetFrameToT"]
    if not fr then return end
    if not _G["TargetFrame"] then return end

    -- Capture la position d'origine (une seule fois)
    if not totOriginal then
        local point, relTo, relPoint, x, y = fr:GetPoint(1)
        if not point then return end
        totOriginal = {
            point = point,
            relTo = relTo,
            relPoint = relPoint,
            x = x or 0,
            y = y or 0,
        }
    end

    -- FRAME PROTEGEE : TargetFrameToT est une frame d'unite, ses
    -- ancres sont protegees en combat (ADDON_ACTION_BLOCKED trace :
    -- ClearAllPoints refuse). On n'applique QUE hors combat ; la
    -- boucle 5 Hz reapplique automatiquement la position configuree
    -- des la fin du combat (delai max 0,2 s, imperceptible)
    if InCombatLockdown() then return end

    if db.moveTot then
        fr:ClearAllPoints()
        if totOriginal.relTo then
            fr:SetPoint(totOriginal.point, totOriginal.relTo,
                totOriginal.relPoint,
                totOriginal.x + db.totX,
                totOriginal.y + db.totY)
        else
            -- pas de frame relative : on ancre a TargetFrame
            fr:SetPoint("BOTTOMLEFT", TargetFrame, "BOTTOMLEFT",
                totOriginal.x + db.totX,
                totOriginal.y + db.totY)
        end
    else
        -- Option desactivee : restaure la position d'origine
        fr:ClearAllPoints()
        if totOriginal.relTo then
            fr:SetPoint(totOriginal.point, totOriginal.relTo,
                totOriginal.relPoint, totOriginal.x, totOriginal.y)
        else
            fr:SetPoint("BOTTOMLEFT", TargetFrame, "BOTTOMLEFT",
                totOriginal.x, totOriginal.y)
        end
    end
end

-- =============================
-- Logique : nameplates - fix des icones de controle de foule (CC)
-- =============================
-- Place les icones CC a droite du badge de niveau et les agrandit.
-- Structure des nameplates (client Forever) :
--   UnitFrame.PlayerLevelDiffFrame             badge de niveau
--   UnitFrame.AurasFrame.CrowdControlListFrame liste des debuffs CC
--   UnitFrame.AurasFrame.LossOfControlFrame    icone d'incapacite
-- Les elements d'UI de base ne sont pas modifies ailleurs.

local ccHooked = setmetatable({}, { __mode = "k" })

-- Cible d'ancrage : le badge de niveau s'il est visible,
-- sinon le bord droit de la barre de vie
local function CCAnchorTarget(unitFrame)
    local badge = unitFrame.PlayerLevelDiffFrame
    if badge and badge:IsShown() then
        return badge, db.ccGap
    end
    return unitFrame.HealthBarsContainer, 5
end

-- Restaure la position et l'echelle par defaut des icones CC
local function RestoreCC(unitFrame)
    local auras = unitFrame.AurasFrame
    if not auras then return end
    local anchor = unitFrame.HealthBarsContainer
    local cc = auras.CrowdControlListFrame
    if cc then
        cc:SetScale(1)
        cc:ClearAllPoints()
        if anchor then
            cc:SetPoint("LEFT", anchor, "RIGHT", 5, 0)
        end
    end
    local loc = auras.LossOfControlFrame
    if loc then
        loc:SetScale(auras.auraItemScale or 1)
        loc:ClearAllPoints()
        if anchor then
            loc:SetPoint("LEFT", anchor, "RIGHT", 5, 0)
        end
    end
end

local function PlaceCC(unitFrame)
    local auras = unitFrame.AurasFrame
    if not auras then return end
    local anchor, x = CCAnchorTarget(unitFrame)
    if not anchor then return end

    -- Liste CC : Blizzard ne touche pas son echelle, on l'agrandit ici
    local cc = auras.CrowdControlListFrame
    if cc then
        local scale = db.ccScale
        cc:SetScale(scale)
        cc:ClearAllPoints()
        -- Les offsets d'un frame mis a l'echelle sont dans son
        -- propre systeme d'unites : on compense
        cc:SetPoint("LEFT", anchor, "RIGHT", x / scale, 0)
    end

    -- Icone d'incapacite : Blizzard la re-scaled a chaque maj,
    -- donc l'echelle est appliquee dans ScaleCCLoC
    local loc = auras.LossOfControlFrame
    if loc then
        local scale = (auras.auraItemScale or 1) * db.ccScale
        loc:ClearAllPoints()
        loc:SetPoint("LEFT", anchor, "RIGHT", x / scale, 0)
    end
end

-- Applique l'echelle a l'icone d'incapacite (rappelee a chaque refresh)
local function ScaleCCLoC(auras)
    local loc = auras and auras.LossOfControlFrame
    if not loc then return end
    if db and db.ccFix then
        loc:SetScale((auras.auraItemScale or 1) * db.ccScale)
    else
        loc:SetScale(auras.auraItemScale or 1)
    end
    local unitFrame = auras:GetParent()
    if unitFrame then pcall(PlaceCC, unitFrame) end
end

-- Throttle par plaque (optimisation dark-83) : le client
-- repositionne ses nameplates en continu pendant le deplacement,
-- chaque UpdateAnchors declenchait une reapplication complete -
-- 5 reapplications/s par plaque suffisent pour que l'icone reste
-- collee ; table en cles faibles (les plates vivent et meurent)
local ccLastApply = setmetatable({}, { __mode = "k" })

-- Applique le fix (ou la restauration) a une nameplate.
-- force = true : ignore le throttle (nouvelle plaque, badge,
-- changement d'option) ; force = false (hook UpdateAnchors) :
-- limite a 5 fois/s par plaque
-- dark-164 : workaround du bug client - les CC ne s'affichent
-- PAS sur les nameplates des joueurs ennemis en monde ouvert ni
-- en duel (ils s'affichent en BG/arene). Cause (issue
-- forever-bugs #383) : le client desactive la
-- CrowdControlListFrame pour les joueurs ennemis hors instances
-- (C_LossOfControl ne fournit de donnees qu'en instancie) ; en
-- forcant Show() la liste s'affiche et le contenu est gere par le
-- client. Identique au bug retail Midnight documente sur les
-- forums Blizzard (nameplates don't show CC in world pvp).
local function ForceWorldCC(unitFrame)
    if not (db and db.ccWorldPvP) then return end
    -- dark-165 : ne JAMAIS forcer en instance (BG/arene) - le
    -- client y affiche deja le CC par l'icone de perte de
    -- controle ; notre Show() inconditionnel doublait les icones
    -- superposees (retour utilisateur BG) ; le bug vise UNIQUEMENT
    -- le monde ouvert et les duels
    local oki, inInst = pcall(IsInInstance)
    if oki and inInst then return end
    local auras = unitFrame.AurasFrame
    local cc = auras and auras.CrowdControlListFrame
    if not cc then return end
    local u = unitFrame.unit
    if not u then return end
    local okp, isPlayer = pcall(UnitIsPlayer, u)
    local oke, isEnemy = pcall(UnitIsEnemy, "player", u)
    if okp and isPlayer and oke and isEnemy then
        local oks, shown = pcall(cc.IsShown, cc)
        if not (oks and shown) then
            pcall(cc.Show, cc)
        end
    end
end

local function ApplyCC(unitFrame, force)
    if db and db.ccFix then
        if not force then
            local last = ccLastApply[unitFrame]
            local now = GetTime()
            if last and (now - last) < 0.2 then return end
            ccLastApply[unitFrame] = now
        end
        pcall(PlaceCC, unitFrame)
        pcall(ScaleCCLoC, unitFrame.AurasFrame)
        pcall(ForceWorldCC, unitFrame)
    else
        pcall(RestoreCC, unitFrame)
    end
end

local function HookCC(unitFrame)
    if ccHooked[unitFrame] then return end
    ccHooked[unitFrame] = true

    -- Blizzard repositionne les nameplates regulierement :
    -- on re-applique apres chaque mise en page
    if unitFrame.UpdateAnchors then
        -- throttled : les repositionnements en rafale pendant le
        -- deplacement sont limites a 5/s par plaque
        hooksecurefunc(unitFrame, "UpdateAnchors",
            function(uf) ApplyCC(uf, false) end)
    end

    local auras = unitFrame.AurasFrame
    if auras and auras.RefreshLossOfControl then
        hooksecurefunc(auras, "RefreshLossOfControl", function(a)
            pcall(ScaleCCLoC, a)
        end)
    end

    -- Le badge de niveau apparait/disparait : recalculer la position
    local badge = unitFrame.PlayerLevelDiffFrame
    if badge then
        badge:HookScript("OnShow", function() pcall(ApplyCC, unitFrame, true) end)
        badge:HookScript("OnHide", function() pcall(ApplyCC, unitFrame, true) end)
    end
end

local function OnPlateFrame(plate)
    if not plate or (plate.IsForbidden and plate:IsForbidden()) then return end
    local unitFrame = plate.UnitFrame
    if not unitFrame then return end
    HookCC(unitFrame)
    ApplyCC(unitFrame, true)
end

-- Applique le fix (ou la restauration) a toutes les nameplates actives
local function ApplyCCToAllPlates()
    local ok, plates = pcall(C_NamePlate.GetNamePlates)
    if not ok then return end
    for _, plate in ipairs(plates or {}) do
        if plate.UnitFrame and not (plate.IsForbidden and plate:IsForbidden()) then
            ApplyCC(plate.UnitFrame, true)
        end
    end
end

local ccFrame = CreateFrame("Frame")
ccFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
ccFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
ccFrame:SetScript("OnEvent", function(_, event, unit)
    if not db then return end
    if event == "NAME_PLATE_UNIT_ADDED" then
        local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
        if ok then OnPlateFrame(plate) end
    else
        ApplyCCToAllPlates()
    end
end)

-- =============================
-- Logique : fix du paging de la barre 1 en furtif (voleur)
-- =============================
-- Le bug : la barre d'action 1 ne change pas de page quand le voleur
-- passe en furtif. Le fix force la page des boutons ActionButton1-12
-- via un controleur securise (fonctionne meme en combat).
-- Le reste (vehicule, override, possess, mort...) reste a Blizzard.

local stealthInstalled = false
local stealthController = nil
local stealthIsRogue = false

-- Etat "stealth" -> page 7 (barre bonus voleur) ; sinon retour au natif
local STEALTH_SNIPPET = [[
    local page
    if newstate == "stealth" then
        page = 7 -- premiere barre bonus : furtif du voleur
    end
    for index = 1, 12 do
        local button = self:GetFrameRef("button" .. index)
        if button:GetAttribute("actionpage") ~= page then
            button:SetAttribute("actionpage", page)
        end
    end
]]

local function InstallStealthBar()
    if stealthInstalled or InCombatLockdown() or not db then return end
    if not db.stealthBar or not stealthIsRogue then return end
    -- Attend que la barre 1 et ses 12 boutons existent
    if not MainActionBar then return end
    for index = 1, 12 do
        if not _G["ActionButton" .. index] then return end
    end

    local controller = CreateFrame("Frame", nil, UIParent,
        "SecureHandlerStateTemplate")
    for index = 1, 12 do
        controller:SetFrameRef("button" .. index, _G["ActionButton" .. index])
    end
    controller:SetAttribute("_onstate-page", STEALTH_SNIPPET)
    -- "native" est l'etat par defaut du driver : seule la condition
    -- [stealth] a besoin d'etre distinguee
    RegisterStateDriver(controller, "page", "[stealth] stealth; native")

    stealthController = controller
    stealthInstalled = true
    print("|cff00ff00[" .. ADDON .. "]|r Fix de la barre furtif actif.")
end

local function UninstallStealthBar()
    if not stealthInstalled or InCombatLockdown() then return end
    -- Retire le driver et rend ses pages natives aux 12 boutons
    pcall(UnregisterStateDriver, stealthController, "page")
    pcall(stealthController.Execute, stealthController, [[
        for index = 1, 12 do
            local button = self:GetFrameRef("button" .. index)
            button:SetAttribute("actionpage", nil)
        end
    ]])
    stealthController:Hide()
    stealthController = nil
    stealthInstalled = false
    print("|cffffd200[" .. ADDON .. "]|r Fix de la barre furtif desactive.")
end

-- =============================
-- Logique : dark mode - bordures des boutons en noir
-- =============================
-- Teinte la texture "Normal" de chaque bouton d'action (c'est elle qui
-- dessine la bordure) en noir. Re-applique a chaque passage car le
-- client recree ces textures quand une action change de slot.

local function UpdateDarkBorders()
    local prefixes = { "ActionButton" }
    for _, entry in ipairs(SIDE_BARS) do
        if entry.buttons ~= "ActionButton" then
            prefixes[#prefixes + 1] = entry.buttons
        end
    end
    -- Boutons de bijoux du ForeverTrinketMenu (s'ils existent :
    -- test a chaque passage, aucun acces si l'addon est absent)
    prefixes[#prefixes + 1] = "ForeverTrinketMenuSlot"

    -- Barre de posture/stance (voleur, guerrier, druide...) :
    -- ignoree proprement pour les classes qui n'en ont pas
    prefixes[#prefixes + 1] = "StanceButton"

    for _, prefix in ipairs(prefixes) do
        local maxButtons = 12
        if prefix == "ForeverTrinketMenuSlot" then
            maxButtons = 2
        elseif prefix == "StanceButton" then
            maxButtons = 6
        end
        for i = 1, maxButtons do
            local btn = _G[prefix .. i]
            if btn and btn.GetNormalTexture then
                local tex = btn:GetNormalTexture()
                if tex then
                    if db.darkBorders then
                        tex:SetVertexColor(0, 0, 0)
                    else
                        tex:SetVertexColor(1, 1, 1)
                    end
                end
            end
        end
    end

    -- Boutons ItemRack (IRFButton13/14) : ignores si l'addon n'est pas
    -- installe ou si ces boutons n'ont pas ete ajoutes a l'interface
    for _, name in ipairs({ "IRFButton13", "IRFButton14" }) do
        local btn = _G[name]
        if btn and btn.GetNormalTexture then
            local tex = btn:GetNormalTexture()
            if tex then
                if db.darkBorders then
                    tex:SetVertexColor(0, 0, 0)
                else
                    tex:SetVertexColor(1, 1, 1)
                end
            end
        end
    end
end

-- Dark mode des elements d'interface. Retour a la traversersee
-- recursive (la seule methode qui atteint reellement les textures
-- de ce client), mais avec des filtres de nom pour ne teinter que
-- les habillages/bordures et proteger les contenus utiles.

-- Ne jamais teinter les textures portant ces mots dans leur nom.
-- NB : "Text" est volontairement ABSENT : le vrai texte est fait de
-- fontstrings (pas de textures), et ce mot-cle excluait a tort les
-- textures de bordure des tooltips nommees "GameTooltipTexture1..30"
-- Icones protegees par fileID (identifiees par /puitrace) : les
-- icones rondes 42x42 du panneau raid (roles, fleche, ready check)
-- et du LFG ne peuvent pas etre separees de l'art de bordure par
-- la taille ; leur fileID est un identifiant stable
local DARK_PROTECT_FILEIDS = {
    -- icones rondes du panneau raid (roles, fleche, ready check)
    [8268365] = true,
    [8508140] = true,
    -- icones de marqueurs de monde et cases a cocher (trace)
    [5524932] = true,
    [130751] = true,
    [130752] = true,
    [130753] = true,
    [130754] = true,
    [130755] = true,
    -- icone options (engrenage, trace)
    [374215] = true,
    [374216] = true,
    -- flash jaune de l'etat charge des points de combo (trace PRD)
    [137012] = true,
    -- crest de faction / logo PVP Alliance du cadre joueur
    -- (trace /puitrace PlayerFrame : 40x40 [couleur] fileID 5171843)
    [5171843] = true,
}

local DARK_EXCLUDES = {
    "Icon", "Portrait", "Fill", "Background", "Overlay", "Highlight",
    "Thumb", "Mask", "Health", "Mana", "Power", "Absorb",
    "Heal", "Rested", "Buff", "Debuff", "Loss", "Status", "Animation",
    "Spell", "Cast", "Combo", "Leader", "Guide", "Ready", "PVP",
    "Quest", "Timer", "HitIndicator", "CrowdControl",
}

-- Ne pas descendre dans les sous-frames contenant ces mots
-- (interieurs des barres de vie/mana/xp, portraits, icones, boutons)
local DARK_SKIP_DESCEND = {
    "Bar", "Area", "Icon", "Buff", "Debuff", "Text", "Button", "Auras",
    "Portrait", "Model", "Cover", "Crop",
    -- boutons de fermeture (trace : ItemRefTooltip.CloseButton, le X
    -- d'une bulle d'aide d'item avait ete teint en noir) : on ne
    -- descend JAMAIS dedans, le X reste lisible dans toutes les frames
    "CloseButton",
}

-- Texture sans nom qui est en realite un contenu a ne pas teinter
-- (portrait, icone) : detectee par son chemin de fichier (toujours
-- applique) ou par sa forme carree de taille moyenne (l'art de
-- bordure, lui, est une bande large ou fine ; desactive pour les
-- auras ou la bordure est justement carree et ou seule la
-- protection par chemin s'applique)
local function IsContentTexture(region, shapeCheck, numericCheck)
    local ok, path = pcall(region.GetTexture, region)
    if ok and type(path) == "string" then
        path = path:lower()
        if path:find("portrait", 1, true) or path:find("icon", 1, true) then
            return true
        end
    end
    -- Une icone de sort est posee par un identifiant numerique
    -- (SetTexture(fileID)) : GetTexture() renvoie un NOMBRE. Ce test
    -- n'est active que pour les auras (noShapeCheck), car l'art de
    -- bordure des cadres peut aussi utiliser un fileID.
    if numericCheck and ok and type(path) == "number" then
        return true
    end
    if shapeCheck then
        local ok2, w, h = pcall(function()
            return region:GetWidth(), region:GetHeight()
        end)
        -- garde TAINT (dark-150, erreur /puidark ligne 958) : les
        -- dimensions peuvent etre des NOMBRES SECRETS - la
        -- comparaison "w >= 24" faisait JETER "attempt to compare
        -- secret number" et ABORTAIT toute la passe dark de la frame
        -- (clignotement tooltip du sac : la passe mourait en plein
        -- milieu a chaque tick sur la texture taintee du bloc
        -- 'remplacement') ; type() reste permis sur une valeur secrete
        if ok2 and type(w) == "number" and type(h) == "number"
            and w >= 24 and h >= 24 then
            local ratio = w / h
            if ratio > 0.75 and ratio < 1.33 then
                return true
            end
        end
    end
    return false
end

-- Elements d'interface a teinter. unnamedDepth = profondeur
-- maximale pour teinter les textures SANS NOM (l'art de bordure
-- vit pres de la racine ; pour les auras, il faut descendre plus
-- loin dans AuraContainer, les icones etant protegees par la
-- detection carree IsContentTexture).
local DARK_FRAMES = {
    -- PlayerFrame : traitement etendu (fstack) - les ressources de
    -- classe peuvent vivre sous PlayerFrameContentContextual, pas
    -- seulement dans ComboFrame ; memes regles que ComboFrame :
    -- anneaux (fileID 4902602, 8474117) forces par tintFileIds,
    -- hook anti-pulsation, portee 6 niveaux
    -- Retour au traitement leger d'origine : l'extension profonde
    -- (dark-70) ne contribuait pas aux orbes (elles vivent dans
    -- ComboFrame) et creait le bug du logo PvP ; la regle de
    -- protection 8036209 reste en place par securite
    { name = "PlayerFrame",
      namedExcludes = { "PVP", "Faction", "Alliance", "Horde" } },
    -- dark-149 : target frame restee DOREE en BG (ciblage d'un
    -- joueur ennemi, retour utilisateur + capture : bordure de
    -- Grizelda Skullcrush dore, sa cible-de-cible noire) - le jeu
    -- REPOSE la couleur de la bordure au ciblage APRES notre passe
    -- (probablement la meme race que l'elite amical non reproduit
    -- du dark-139) ; hooks instantanes comme les tooltips, la
    -- bordure est re-noircie dans la frame du recoloration
    { name = "TargetFrame",
      hookNamed = true, hookUnnamed = true,
      hookSetters = true },
    { name = "FocusFrame",
      hookNamed = true, hookUnnamed = true,
      hookSetters = true },
    { name = "MicroMenu" },
    { name = "BagsBar" },
    { name = "MainMenuBarBackpackButton" },
    { name = "MinimapButtonButtonButton" },   -- addon MinimapButtonButton
    { name = "MainStatusTrackingBarContainer" },   -- xp / pvp
    { name = "SecondaryStatusTrackingBarContainer" }, -- reputation
    { name = "MinimapBackdrop" },             -- anneau autour de la minimap
    { name = "ObjectiveTrackerFrame" },       -- traqueur de quetes (NineSlice)
    -- Headers du traqueur : leur fond s'appelle "...Header.Background",
    -- on leve l'exclusion "Background" juste pour eux
    { name = "ObjectiveTrackerFrame.Header", allowBackground = true, descendButtons = true, minimizeGuard = true },
    -- Header "QUETES" et sa bordure dessous : leve l'exclusion
    -- "Background" et descend un peu pour la texture sous le titre
    { name = "QuestObjectiveTracker", allowBackground = true, unnamedDepth = 2, descendButtons = true, minimizeGuard = true },
    -- Traqueur de recettes de metier : meme schema que le traqueur
    -- de quetes - le header possede une texture "Background" (le fond
    -- colore) et un "Glow" (halo), identifies par fstack :
    -- ProfessionsRecipeTracker.Header.Background / .Glow / .Text
    { name = "ProfessionsRecipeTracker", allowBackground = true, unnamedDepth = 2, minimizeGuard = true },
    { name = "ProfessionsRecipeTracker.Header", allowBackground = true, unnamedDepth = 2, minimizeGuard = true },
    -- Fenetres de jeu restantes : competences/talents, metiers,
    -- guilde, personnage, grimoire, amis, entraeneur. Leur bordure
    -- NineSlice moderne est geree par DarkenModernBorder
    -- (SetBorderColor + hook), leurs fonds par la teinte classique
    -- unnamedDepth = -1 : AUCUNE texture sans nom teintee dans ces
    -- fenetres - seules les textures NOMMEES (bordures, onglets,
    -- "Background" via allowBackground) et le SetBorderColor des
    -- bordures NineSlice sont traites ; les icones de sorts, les
    -- fonds de rangs "Rang X" et les arbres de talents gardent leur
    -- rendu d'origine (sinon textes illisibles / icones noircies)
    { name = "PlayerSpellsFrame", allowBackground = true, unnamedDepth = -1 },
    { name = "ProfessionsFrame", allowBackground = true, unnamedDepth = -1 },
    { name = "GuildFrame", allowBackground = true, unnamedDepth = -1 },
    { name = "CharacterFrame", allowBackground = true, unnamedDepth = -1 },
    { name = "SpellBookFrame", allowBackground = true, unnamedDepth = -1 },
    { name = "FriendsFrame", allowBackground = true, unnamedDepth = -1 },
    { name = "TrainerFrame", allowBackground = true, unnamedDepth = -1 },
    -- Fenetres de menu restantes, identifiees par fstack : chacune
    -- possede un NineSlice (bordure moderne geree par SetBorderColor)
    -- et des fonds nommes ("Background", "Bg", "TopTileStreaks",
    -- "Filligree"...). unnamedDepth = -1 : le contenu sans nom
    -- (icones de roles, punaises de carte, vignettes) reste intact
    { name = "LegacySystemFrame", allowBackground = true, unnamedDepth = -1 },
    { name = "CollectionsJournal", allowBackground = true, unnamedDepth = -1 },
    { name = "CatalogShopFrame", allowBackground = true, unnamedDepth = -1 },
    { name = "LFGParentFrame", allowBackground = true, unnamedDepth = -1 },
    { name = "LFGListingFrame", allowBackground = true, unnamedDepth = -1 },
    { name = "CommunitiesFrame", allowBackground = true, unnamedDepth = -1 },
    { name = "WorldMapFrame", allowBackground = true, unnamedDepth = -1 },
    -- Menu d'echap (fstack : GameMenuFrame.Border.Bg / .TopEdge) ;
    -- descendButtons pour teinter aussi les boutons du menu
    -- (Options, Deconnexion, Quitter...)
    { name = "GameMenuFrame", allowBackground = true, unnamedDepth = -1, descendButtons = true },
    -- Fenetres ouvertes par les boutons du chat et le bouton Social
    -- (fstack) : canaux (ChannelFrame) et Social (SocialUIFrame),
    -- meme modele NineSlice + Bg + TopTileStreaks que les autres menus
    { name = "ChannelFrame", allowBackground = true, unnamedDepth = -1 },
    { name = "SocialUIFrame", allowBackground = true, unnamedDepth = -1 },
    -- Sacs : ContainerFrame1-11 (version dispatchee, selon le nombre
    -- de sacs equipes) + ContainerFrameCombinedBags (option sac
    -- combine). Les frames inexistantes selon l'option sont
    -- simplement absentes de _G : aucun risque d'erreur, la boucle
    -- les ignore (if fr then). Les emplacements d'objets ne sont
    -- pas touches (filtre "Button" de la descente)
    { name = "ContainerFrameCombinedBags", allowBackground = true, unnamedDepth = -1 },
    { name = "ContainerFrame1", allowBackground = true, unnamedDepth = -1 },
    { name = "ContainerFrame2", allowBackground = true, unnamedDepth = -1 },
    { name = "ContainerFrame3", allowBackground = true, unnamedDepth = -1 },
    { name = "ContainerFrame4", allowBackground = true, unnamedDepth = -1 },
    { name = "ContainerFrame5", allowBackground = true, unnamedDepth = -1 },
    { name = "ContainerFrame6", allowBackground = true, unnamedDepth = -1 },
    { name = "ContainerFrame7", allowBackground = true, unnamedDepth = -1 },
    { name = "ContainerFrame8", allowBackground = true, unnamedDepth = -1 },
    { name = "ContainerFrame9", allowBackground = true, unnamedDepth = -1 },
    { name = "ContainerFrame10", allowBackground = true, unnamedDepth = -1 },
    { name = "ContainerFrame11", allowBackground = true, unnamedDepth = -1 },
    -- Ressources personnelles (fstack) : HealthBarsContainer,
    -- ClassFrameContainer, PowerBar. ATTENTION : les textures nommees
    -- y sont fonctionnelles - namedExcludes protege les indicateurs
    -- de classe charges (Charged, SlashFB), les glows, le feedback
    -- de la power bar et la perte de vie temporaire ; les fonds
    -- d'habillage (BGActive/BGInactive/BGShadow) passent en noir ;
    -- le contenu sans nom (remplissages des barres) est protege
    -- unnamedDepth = 3 : atteint les bordures SANS NOM des barres
    -- et des orbes ; les remplissages sont proteges par le mecanisme
    -- GetStatusBarTexture. Les ANNEAUX par defaut (beige) des points
    -- de combo sont teints (ChargedFrameInactive, SlashFBUncharged),
    -- les textures d'ETAT CHARGE restent colorees pour garder le
    -- point visible quand il se charge (ChargedFrameActive,
    -- SlashFBCharged, glows)
    -- dark-162 : tintFileIds RETIRE - les fileIDs 4902602/8474117
    -- ne sont pas de simples anneaux mais l'art KIT D'ORBE ENTIER
    -- (instances 14 a 43 px, la 43x43 couvre tout l'orbe) : les
    -- noircir noircissait les POINTS DE COMBO en entier (retours
    -- BG Arathi puis instance, NON reparable par reload = teinte
    -- permanente du moteur, pas une course de hooks). Les points
    -- de combo sont un INDICATEUR DE CONTENU colore (etat de
    -- ressource), pas de l'art decoratif : EXCLUSION COMPLETE du
    -- dark mode, les orbes gardent les couleurs du jeu
    -- dark-163 : protectFileIds - le kit d'orbe (4902602/8474117)
    -- existe en instances de 14 a 43 px ; celles < 24 px passent
    -- SOUS le seuil de detection des icones et etaient teintes par
    -- la passe des textures sans nom : les points de combo du
    -- MILIEU DE L'ECRAN (barre personnelle) passaient au noir une
    -- demi-seconde apres leur apparition (brievement rouge puis
    -- noir - notre passe 2 Hz). Ces fileIDs ne sont JAMAIS teints.
    { name = "PersonalResourceDisplayFrame", allowBackground = true,
      unnamedDepth = 5,
      namedExcludes = { "ChargedFrameActive", "SlashFBCharged",
                        "Glow", "Feedback", "Loss", "healthBar" },
      protectFileIds = { [4902602] = true, [8474117] = true },
      maxDepth = 6, hookUnnamed = true },
    -- LootFrame (fstack : LootFrame.NineSlice) : la fenetre de
    -- butin - bordures NineSlice modernes gerees par
    -- DarkenModernBorder (SetBorderColor + hook anti-recoloration)
    { name = "LootFrame", allowBackground = true },
    -- ComboFrame (identifiee par /puihunt) : la frame des points
    -- de combo, SEPAREE de la PersonalResourceDisplayFrame - c'est
    -- elle qui dessine les orbes avec l'anneau beige. Traitement
    -- complet calibre sur la PRD : bordures sans nom teintes, hook
    -- anti-recoloration (pulsation), flash jaune protege par fileID
    -- tintFileIds (trace /puitrace) : les pieces 43x43 et 25x25 de
    -- l'orbe (8474117, 4902602) sont classees "icone" par le
    -- detecteur de forme (carre >= 24) alors que ce sont les
    -- ANNEAUX ; le ciblage par fileID force leur teinte quel que
    -- soit le verdict de forme
    -- fileIdOnly (preuve /puistate dark-89 : "70 tex, 70 noires,
    -- 0 nommees") : les textures d'etat du point charge (BGActive,
    -- FXCharged... affiches par fstack mais SANS NOM en Lua) portent
    -- le remplissage rouge - la teinte en aveugle (unnamedDepth 5)
    -- les noircissait toutes. En mode fileID seul, seuls les
    -- anneaux (4902602/8474117) restent teints en noir, tout le
    -- reste - remplissage rouge, halos d'etat - garde ses couleurs.
    -- dark-162 : entree ComboFrame SUPPRIMEE - les orbes de points
    -- de combo (fileIDs 4902602/8474117) sont le kit d'orbe ENTIER
    -- et le dark-89 les noircissait en totalite par intermittence
    -- (etats de taille variables 14-43 px selon le contexte). Les
    -- points de combo gardent les couleurs du jeu, aucune teinte,
    -- aucun hook sur cette frame.
    -- Gestionnaire d'horloge (fstack : TimeManagerFrame.NineSlice,
    -- .TopEdge, TopTileStreaks, TimeManagerFrameBg + le chronometre
    -- TimeManagerStopwatchFrame enfant) : meme modele NineSlice + Bg
    -- + TopTileStreaks que ChannelFrame/SocialUIFrame. Fenetres NON
    -- OUVERTES par defaut : la resolution dynamique + le hook OnShow
    -- les prennent en charge des leur premiere ouverture. Les croix
    -- de fermeture et les petites icones restent protegees par les
    -- mecanismes existants (DARK_SKIP_DESCEND "CloseButton" dark-85,
    -- filtre de taille des icones) - pas de X tout noir ni de fenetre
    -- entierement noire (les champs texte et boutons ne sont pas
    -- touches par la descente)
    { name = "TimeManagerFrame", allowBackground = true, unnamedDepth = -1 },
    -- Chronometre (source fstack : Blizzard_TimeManager.xml:265,
    -- StopwatchTabFrame + StopwatchTabFrameMiddle, l'onglet du
    -- chronometre) : meme modele, entree separee car la frame onglet
    -- est autonome
    -- bordure DROITE du chronometre : frame enfant SANS NOM
    -- (fstack : StopwatchFrame.b63c1110, source
    -- Blizzard_TimeManager.xml:206) - unnamedDepth = 1 l'atteint
    -- (unnamedDepth = -1 protegeait la texture en ignorant les sans
    -- noms). Les chiffres du chrono sont des FontStrings, jamais
    -- touches par la teinte
    { name = "StopwatchFrame", allowBackground = true, unnamedDepth = 1 },
    { name = "StopwatchTabFrame", allowBackground = true, unnamedDepth = -1 },
    { name = "TimeManagerStopwatchFrame", allowBackground = true, unnamedDepth = -1 },
    -- Calendrier (fstack : CalendarFrame + CalendarFrameTopMiddle
    -- Texture, source Blizzard_Calendar.xml:5) : fenetre SANS
    -- descente dans les boutons (pas de descendButtons) - les cases
    -- des jours et leurs evenements (fonds verts/violets, icones,
    -- decorations de fete) sont des boutons, jamais touches ;
    -- unnamedDepth = -1 : seules les textures NOMMEES de la fenetre
    -- sont teintees (barre superieure, fond), les icones sans nom
    -- protegees. Le navigateur de mois, le filtre et la croix de
    -- fermeture gardent leurs couleurs (CloseButton exclu, dark-85)
    { name = "CalendarFrame", allowBackground = true, unnamedDepth = -1 },
    -- Minicarte de champ de bataille (fstack :
    -- BattlefieldMapFrame + .BorderFrame + .ScrollContainer.Child
    -- + .TiledBackground nomme) : la carte BG. unnamedDepth = -1 :
    -- les enfants SANS NOM a haut niveau frame (fstack : Child.
    -- fc6b8890, .5d18c850...) sont les ICONES D'OBJECTIFS du BG
    -- (cimetieres, tours, drapeaux) - JAMAIS teintees ; seules les
    -- textures NOMMEES passent en dark (le fond TiledBackground,
    -- la bordure BorderFrame via ses regions nommees/NineSlice par
    -- DarkenModernBorder). Le rendu de la carte elle-meme n'est pas
    -- une texture de frame : intact
    { name = "BattlefieldMapFrame", allowBackground = true, unnamedDepth = 1 },
    -- SUITE dark-114/115 : l'entree directe "BattlefieldMapFrame.
    -- BorderFrame" est INUTILE - preuve /puistate : cette frame
    -- n'est pas dans _G (les enfants nommes de Blizzard ne sont
    -- pas des globaux). La bordure dorÃ©e reste intacte car sur ce
    -- client les NOMS des textures de BorderFrame (fstack : .Right,
    -- .TopRight...) sont INACCESSIBLES en Lua (valeur secrete du
    -- taint, meme phenomene que le Header du traqueur, dark-94/96) :
    -- le moteur les voit SANS NOM, et unnamedDepth = -1 interdisait
    -- toute teinte sans nom. unnamedDepth = 1 : les textures sans
    -- nom de la profondeur 1 (BorderFrame et le tab de titre) sont
    -- teintees ; les ICONES D'OBJECTIFS du BG (fstack : Child.fc6b*,
    -- pin frames aux niveaux 3-5) sont bien plus profondes et restent
    -- protegees
    -- (entree retiree : BattlefieldMapFrame.BorderFrame)
    -- Marchand (fstack : MerchantFrame + .NineSlice + .NineSlice.
    -- TopLeftCorner + .PortraitContainer) : bordure NineSlice
    -- moderne geree par DarkenModernBorder (SetBorderColor + hook
    -- anti-recoloration). Les articles du marchand sont des BOUTONS
    -- (jamais descendus sans descendButtons), le portrait est exclu
    -- par le mot-cle "Portrait", les icones pieces d'or/argent
    -- protegees par le filtre de forme. Ouverte seulement chez un
    -- PNJ marchand : resolution dynamique + hook OnShow
    -- dark-132/133 : skipDescendKeywords - le contenu (liste
    -- d'objets, changement de page/onglet rachat) garde son parchemin
    -- clair et son texte naturel (choix utilisateur) ; seuls le
    -- header, la bordure et le bas de la fenetre restent en dark.
    -- "Inset" : le fond de la zone (retourne clair, dark-132 valide).
    -- "Item" : les EMPACEMENTS (fstack : MerchantItem1..N) - leur nom
    -- ne contient PAS "Button" donc la garde des boutons ne jouait
    -- pas et la descente teignait leur art de slot (dark-133) ;
    -- couvre aussi l'emplacement de rachat (MerchantBuyBackItem)
    { name = "MerchantFrame", allowBackground = true,
      unnamedDepth = -1, skipDescendKeywords = { "Inset", "Item" } },
    -- Hotel des ventes (fstack : AuctionHouseFrame + .NineSlice +
    -- .NineSlice.TopEdge + TopTileStreaks + AuctionHouseFrameBg) :
    -- meme modele NineSlice + Bg + TopTileStreaks que ChannelFrame/
    -- SocialUIFrame. Les objets en vente et les categories sont des
    -- boutons/listes (jamais descendus), la recherche et les onglets
    -- gardent leurs couleurs. Ouverte seulement chez un commissaire
    -- priseur : resolution dynamique + hook OnShow
    { name = "AuctionHouseFrame", allowBackground = true, unnamedDepth = -1 },
    -- Boite aux lettres (fstack : MailFrame + .NineSlice +
    -- .NineSlice.TopEdge + TopTileStreaks + MailFrameBg + InboxFrame
    -- enfant) : meme modele NineSlice + Bg + TopTileStreaks que
    -- ChannelFrame/SocialUIFrame/AuctionHouseFrame. Les lettres et
    -- boutons (Precedent/Tout ouvrir/Suivant, envoi) sont des
    -- boutons, jamais descendus ; les pieces d'or protegees par le
    -- filtre de forme. Ouverte seulement a une boite aux lettres :
    -- resolution dynamique + hook OnShow
    -- Bordure NineSlice (fstack : .NineSlice + enfant sans nom
    -- .5d...), meme PIEGE que la minicarte BG (dark-115) et la
    -- lecture de courrier (dark-123) : les noms des coins sont
    -- inaccessibles en Lua (secrets du taint) -> textures sans nom,
    -- unnamedDepth = -1 les interdisait, et le filtre de forme les
    -- aurait pris pour des icones. Recette du panneau raid (dark-106)
    -- : descente 1 niveau sans filtre de forme, grandes textures
    -- seulement (bigOnly protege les icones internes) ; les lettres
    -- de la boite de reception sont des boutons, jamais touchees
    { name = "MailFrame", allowBackground = true, unnamedDepth = 1,
      bigOnly = true, noShapeCheck = true },
    -- Lecture d'un courrier ouvert (fstack : OpenMailFrame, meme
    -- template SharedUIPanelTemplates.xml:573 que MailFrame) : les
    -- boutons Repondre/Suppr./Fermer, l'icone de l'objet joint et
    -- le texte du courrier ne sont pas touches (boutons et
    -- FontStrings) ; fond et bordure passes en dark
    -- namedExcludes "Stationery" (fstack :
    -- OpenStationeryBackgroundLeft/Right) : le papier a lettre du
    -- message reste CLAIR - le teindre rendait le courrier illisible
    -- (texte naturel noir sur papier noir, dark-119 a 121).
    -- Bordure NineSlice (fstack : .NineSlice.BottomRightCorner)
    -- restee DOREE : comme la minicarte BG (dark-115), les noms de
    -- ses coins sont inaccessibles en Lua (secrets du taint) ->
    -- textures sans nom pour le moteur, et unnamedDepth = -1 les
    -- interdisait. Recette du panneau raid (dark-106) : descente 1
    -- niveau SANS filtre de forme (les coins carres seraient pris
    -- pour des icones), grandes textures seulement (bigOnly protege
    -- les petites icones internes)
    { name = "OpenMailFrame", allowBackground = true, unnamedDepth = 1,
      bigOnly = true, noShapeCheck = true,
      namedExcludes = { "Stationery" } },
    -- Echange entre joueurs (fstack : TradeFrame, meme template
    -- SharedUIPanelTemplates.xml:573 que MailFrame/MerchantFrame) :
    -- les emplacements d'objets sont des boutons (jamais descendus),
    -- l'or protege par le filtre de forme, les encheres/montants en
    -- texte. Ouverte seulement lors d'un echange : resolution
    -- dynamique + hook OnShow
    { name = "TradeFrame", allowBackground = true, unnamedDepth = -1 },
    -- ==== dark-125 : fenetres restantes utilisees par le joueur ====
    -- (les autres - QuestFrame, GossipFrame, TaxiFrame, haut-faits,
    -- codex, ecuries, PVP, file d'attente - sont remplacees par des
    -- addons, aucun besoin). Toutes du template SharedUIPanelTemplates :
    -- recette complete d'entree avec bordure NineSlice SECRETE
    -- pre-traitee (meme piege que MailFrame/minicarte BG : les noms
    -- des coins sont inaccessibles en Lua -> unnamedDepth = 1 +
    -- bigOnly + noShapeCheck, recette panneau raid dark-106) et les
    -- boutons/emplacements proteges par les regles du moteur
    -- Tableau des scores de champ de bataille (touche H en BG).
    -- dark-130 : le vrai nom sur ce client est PVPMatchScoreboard
    -- (fstack : PVPMatchScoreboard + .NineSlice.TopLeftCorner) -
    -- le nom classique BattlegroundScoreFrame est garde en seconde
    -- entree au cas ou le client l'expose aussi. Recette standard :
    -- les lignes de joueurs sont des boutons (jamais descendus),
    -- les icones de classe protegees par le filtre de forme
    { name = "PVPMatchScoreboard", allowBackground = true,
      unnamedDepth = -1 },
    -- Recapitulatif de fin de BG (fstack : PVPMatchResults +
    -- .NineSlice.TopEdge + .content.StoneBg + scrollCategories,
    -- source Blizzard_PVPMatch/Camelot/PVPMatchResults.xml) :
    -- le fond StoneBg passe en dark, les lignes de stats sont des
    -- boutons (proteges), le bouton Quitter la partie garde son art.
    -- Apparait a la fin du match : resolution dynamique + hook OnShow
    { name = "PVPMatchResults", allowBackground = true,
      unnamedDepth = -1 },
    { name = "BattlegroundScoreFrame", allowBackground = true,
      unnamedDepth = 1, bigOnly = true, noShapeCheck = true },
    -- Popups de confirmation ("Etes-vous sur...", abandon...) :
    -- boutons et texte jamais touches (boutons + FontStrings)
    { name = "StaticPopup1", allowBackground = true,
      unnamedDepth = 1, bigOnly = true, noShapeCheck = true },
    { name = "StaticPopup2", allowBackground = true,
      unnamedDepth = 1, bigOnly = true, noShapeCheck = true },
    { name = "StaticPopup3", allowBackground = true,
      unnamedDepth = 1, bigOnly = true, noShapeCheck = true },
    { name = "StaticPopup4", allowBackground = true,
      unnamedDepth = 1, bigOnly = true, noShapeCheck = true },
    -- Separation de pile (choix de quantite) : MILIEU entre dark-125
    -- (tout noir : boutons et header noircis par noShapeCheck) et
    -- dark-126 (plus de dark du tout : le fond de cette fenetre est
    -- une texture SANS NOM). unnamedDepth = 1 AVEC le filtre de
    -- forme actif (contrairement a dark-125) : les bandes de fond/
    -- bordure sont teintees, les CARRES (boutons OK/Annuler, art du
    -- header) restent proteges par IsContentTexture - la meme
    -- config que la minicarte BG (dark-115), validee.
    -- dark-128/129 : les boutons OK/Annuler gardent leur art ROUGE
    -- (choix utilisateur : coherence avec les autres fenetres ou les
    -- boutons ne sont jamais mis en dark). excludeKeywords "Button"
    -- (dark-128) n'a PAS marche : les noms OkayButton/CancelButton
    -- sont SECRETS (taint, preuve fstack) -> skipNameless (nouveau
    -- drapeau moteur) coupe toute descente sans nom pour cette entree
    { name = "StackSplitFrame", allowBackground = true,
      unnamedDepth = 1, skipNameless = true },
    -- Essayage (maj-clic sur un objet) : RETOUR a la recette
    -- standard (dark-125 noircissait le FOND derriere le personnage
    -- - choix utilisateur : ce fond reste visible pour le rendu
    -- des tenues ; le modele est de toute facons exclu, "Model"
    -- dans DARK_SKIP_DESCEND ; boutons et onglets proteges)
    { name = "DressUpFrame", allowBackground = true,
      unnamedDepth = -1 },
    -- Banque : RETOUR a la recette standard (dark-125 rendait les
    -- ONGLETS invisibles - retour aux textures nommees seulement ;
    -- emplacements et pieces d'or proteges par les boutons et le
    -- filtre de forme)
    { name = "BankFrame", allowBackground = true,
      unnamedDepth = -1 },
    -- ==== dark-134 : fenetres d'addons ====
    -- Entrees CONDITIONNELLES par nature : une frame d'addon absent
    -- ou desactive est introuvable -> ignoree proprement (resolution
    -- dynamique : lecture _G puis scan UIParent PARTAGE au max
    -- 1/5 s pour toutes les entrees manquantes, voir dark-130). Le
    -- dark ne s'applique donc que si l'addon est actif.
    -- BugSack (fstack : BugSackFrame + .NineSlice.TopEdge +
    -- .TitleContainer, dialog NineSlice simple) : recette courrier
    -- (dark-123) : bordure + fond teints, le texte des erreurs est
    -- en FontStrings (jamais touche), boutons proteges
    { name = "BugSackFrame", allowBackground = true,
      unnamedDepth = 1, bigOnly = true, noShapeCheck = true },
    -- dark-136 : PIEGE - le mot-cle "Timer" est dans DARK_EXCLUDES
    -- (protection globale des textures de timer : cast bar, chrono) ;
    -- or TOUTES les textures de ce popup contiennent "Timer" ->
    -- la bordure n'etait jamais teinte. allowTimer = true leve
    -- l'exclusion pour CETTE entree seulement. La barre de decompte
    -- reste protegee par la garde des StatusBar ("Bar").
    -- dark-137 : l'autre bordure restee doree (fstack :
    -- TimerTrackerTimer1StatusBarBorder) vit DANS la StatusBar -
    -- jamais descendue par la garde "Bar" du moteur. descendBars =
    -- true autorise la descente pour CETTE entree (le FILL reste
    -- protege systematiquement via GetStatusBarTexture, le
    -- decompte reste vert/rouge lisible)
    -- Popup "le BG est pret !" (fstack : PVPReadyDialog + .Border +
    -- .Border.Bg + .Border.TopEdge, source Blizzard_LFGUILD/
    -- PVPHelper.xml) : recette standard + allowPVP (meme piege que
    -- le timer : "PVP" est dans DARK_EXCLUDES, toutes les textures
    -- du popup sont exclues d'office). Boutons Entrer en bataille /
    -- Quitter la file : boutons, jamais descendus
    { name = "PVPReadyDialog", allowBackground = true,
      unnamedDepth = -1, allowPVP = true,
      namedExcludes = { "Faction", "Emblem", "Logo" } },
    -- dark-138 : la bordure de la BARRE (StatusBarBorder) restait
    -- doree : son nom contient "Status", exclu AVANT "Timer" dans
    -- DARK_EXCLUDES (protection des barres de vie/mana) -> le lever
    -- dark-136 ne jouait jamais. allowTimer leve MAINTENANT aussi
    -- "Status" pour cette entree.
    -- dark-148 : identification REELLE du logo (trace /puitrace,
    -- validee en jeu) : TimerTrackerTimer1GoTexture 256x256 fileID
    -- 516949 [teint] - PAS le blason 8036209 suppose en dark-145.
    -- Son halo GoTextureGlow (516950) etait aussi teint. Les deux
    -- noms contiennent "Go" -> namedExcludes "Go" les protegent ;
    -- les chiffres (Digit1/2, fileID 516951) restent OK (trace :
    -- [couleur 1.00..] non teints, exclusion Digit dark-140 validee)
    -- dark-141 : le LOGO DE FACTION qui apparait apres le 1 (le
    -- depart du combat) etait teint par allowTimer/allowPVP - memes
    -- exclusions nommees que les chiffres (Faction/Emblem/Logo),
    -- sur les DEUX popups BG ; c'est du contenu, jamais une bordure
    -- dark-140 : les GROS CHIFFRES du decompte final (10, 9, 8...)
    -- etaient teints par allowTimer (ils portent "Timer" dans leur
    -- nom, comme tout le popup) et devenaient illisibles - exclus par
    -- namedExcludes "Digit"/"Number" pour rester dans leur rouge/dore
    -- d'origine (choix utilisateur : la bordure en noir, les chiffres
    -- lisibles)
    -- Timer d'attente avant lancement d'un BG (fstack :
    -- TimerTracker + TimerTrackerTimer1 + TimerTrackerTimer1Border
    -- + TimerTrackerTimer1StatusBar) : la bordure nommee est
    -- teintee ; la BARRE de decompte n'est jamais descendue (garde
    -- des StatusBar du moteur) pour garder le remplissage du timer
    -- lisible ; les timers sont crees dynamiquement -> resolution
    -- dynamique, l'entree ne s'applique qu'en file d'attente
    { name = "TimerTracker", allowBackground = true,
      unnamedDepth = -1, allowTimer = true, descendBars = true,
      namedExcludes = { "Digit", "Number", "Faction",
        "Emblem", "Logo", "Go" },
      protectFactionCrest = true },
    -- ==== fin dark-134 ====
    -- Fenetres complementaires (fstack) : macros, panneau des
    -- parametres, gestion des addons, assistance/GM, mode edition
    { name = "MacroFrame", allowBackground = true, unnamedDepth = -1 },
    { name = "SettingsPanel", allowBackground = true, unnamedDepth = -1 },
    { name = "AddonList", allowBackground = true, unnamedDepth = -1 },
    { name = "HelpFrame", allowBackground = true, unnamedDepth = -1 },
    { name = "EditModeManagerFrame", allowBackground = true, unnamedDepth = -1 },
    -- Panneau de gestion de groupe/raid (fstack :
    -- CompactRaidFrameManager + .DisplayFrame + .Background nommee)
    -- Panneau raid : la trace a revele que l'art 222x275 du panneau
    -- (bordure doree, fileID 8430628, ratio 0.81 quasi carre) etait
    -- protege A TORT par le filtre de forme (pris pour une icone) ;
    -- noShapeCheck desactive ce filtre, bigOnly protege toujours les
    -- petites icones et la liste de fileID les rondes (roles, etc.)
    { name = "CompactRaidFrameManager", allowBackground = true, unnamedDepth = 1, bigOnly = true, noShapeCheck = true, descendButtons = true, descendBars = true, excludeKeywords = { "ToggleButton" } },
    -- Boutons de la fenetre de chat (defilement, menu, canaux) :
    -- leurs textures nommees sont teintees, les icones internes
    -- sont protegees par le filtre de contenu
    -- bigOnly : leur bordure est un ART sans nom de la taille du
    -- bouton (>= 24 px, fstack : ChatFrameMenuButton.dd1cd1b0) que
    -- le filtre de forme protegeait a tort comme une icone ; on ne
    -- teinte que les grandes textures sans nom, les petites (icones
    -- internes sans nom, < 20 px) restent intactes
    { name = "ChatFrame1ButtonFrameBottomButton", unnamedDepth = 1, bigOnly = true },
    { name = "ChatFrame1ButtonFrameDownButton", unnamedDepth = 1, bigOnly = true },
    { name = "ChatFrame1ButtonFrameUpButton", unnamedDepth = 1, bigOnly = true },
    { name = "ChatFrameMenuButton", unnamedDepth = 1, bigOnly = true },
    { name = "ChatFrameChannelButton", unnamedDepth = 1, bigOnly = true },
    -- Bouton volume (text-to-speech) ancre a la chatframe, et
    -- bouton Social (QuickJoinToastButton, fstack) avec descente
    -- dans ses sous-boutons FriendsButton / QueueButton pour
    -- teindre leurs bordures nommees et sans nom
    { name = "TextToSpeechButtonFrame", allowBackground = true, unnamedDepth = 1 },
    { name = "QuickJoinToastButton", allowBackground = true, unnamedDepth = 1, descendButtons = true, bigOnly = true },
    -- boutons du chat : allowBackground leve l'exclusion pour
    -- ChatFrame1ButtonFrameBackground (le fond/bordure du conteneur
    -- des boutons, identifie par fstack)
    { name = "ChatFrame1ButtonFrame", allowBackground = true },
    -- Prompt (edit box) du chat : sa bordure doree classique est
    -- dessinee par ChatFrame1EditBoxLeft/Mid/Right (fstack),
    -- regions nommees de ChatFrame1EditBox
    { name = "ChatFrame1EditBox", allowBackground = true, unnamedDepth = 1, hookNamed = true },
    { name = "ChatFrame1Background" },        -- fond de la fenetre de chat
    -- Auras : mode special (auraMode) - on teint la texture "Normal"
    -- de chaque bouton d'aura, qui est par definition sa bordure et
    -- ne peut jamais recouvrir l'icone. Les autres textures (icone,
    -- fond, masque) ne sont pas touchees du tout.
    { name = "BuffFrame",   auraMode = true },
    { name = "DebuffFrame", auraMode = true },
    -- Infobulles (tooltips) : bordure et fond noirs. GameTooltip est
    -- l'infobulle principale ; les autres sont ses variantes
    -- (liens d'objets, comparaisons d'objets). "AddonTooltip" est
    -- l'infobulle du client Forever (buffs des cadres d'unite),
    -- identifiee grace au chasseur /puihunt
    -- dark-147 : les tooltips ne sont PAS dans _G sur ce client
    -- (preuve /puidump find Tip : "Aucune frame") -> la passe
    -- generique UpdateDarkTooltips (scan _G "Tip", hooks dark-143/
    -- 145) ne tourne JAMAIS : ces entrees nommees sont le VRAI
    -- chemin. La comparaison d'objet equipe est la sous-frame
    -- GameTooltipTooltip (trace /puitrace : tuiles de bordure 12x12
    -- nommees GameTooltipTooltipTexture1..N) - le clignotement AH
    -- est le combat recoloration-qualite vs notre passe periodique
    -- sur CES textures. Hooks instantanes sur les 2 entrees reelles
    -- (textures nommees ET sans nom) : re-noircissement meme frame
    -- quand la couleur de rarete est reposee (SetVertexColor /
    -- SetTexture / SetAtlas, tous hookes depuis dark-146)
    { name = "GameTooltip", allowBackground = true,
      unnamedDepth = 2, hookNamed = true, hookUnnamed = true,
      fastRetint = true, hookSetters = true },
    { name = "ItemRefTooltip", allowBackground = true,
      unnamedDepth = 2, hookNamed = true, hookUnnamed = true,
      fastRetint = true, hookSetters = true },
    -- dark-144 : memes clignotements que la GameTooltip sur l'AH
    -- (retour utilisateur : la tooltip de COMPARAISON d'objet equiPE
    -- continuait de flasher) - hookNamed sur les deux tooltips de
    -- comparaison, re-noircissement instantane comme dark-143
    { name = "ShoppingTooltip1", allowBackground = true,
      unnamedDepth = 2, hookNamed = true, fastRetint = true,
      hookSetters = true },
    { name = "ShoppingTooltip2", allowBackground = true,
      unnamedDepth = 2, hookNamed = true, fastRetint = true,
      hookSetters = true },
    -- dark-160 : les comparaisons d'un lien de chat (chasse /puihunt
    -- : ItemRefTooltip affiche) sont des frames SEPAREES nommees
    -- ItemRefShoppingTooltip1/2 - pas couvertes, bordures dorees
    -- (retour utilisateur : les 2 tooltips de comparaison a cote
    -- d'un item clique restaient dorees) ; meme traitement que les
    -- ShoppingTooltips du survol
    { name = "ItemRefShoppingTooltip1", allowBackground = true,
      unnamedDepth = 2, hookNamed = true, fastRetint = true,
      hookSetters = true },
    { name = "ItemRefShoppingTooltip2", allowBackground = true,
      unnamedDepth = 2, hookNamed = true, fastRetint = true,
      hookSetters = true },
    -- Infobulle du client Forever (buffs des cadres d'unite) :
    -- traversee plus profonde, sa bordure peut etre imbricke
    -- (NineSlice comme le traqueur de quetes)
    { name = "AddonTooltip", allowBackground = true, unnamedDepth = 4 },
    -- DPS meter du client : fenetre + header (meme schema que le
    -- traqueur de quetes) ; les barres de degats sont dans des
    -- sous-frames "Bar" non visitees
    -- bigOnly : le bouton minimize possede 2 textures sans nom
    -- (fstack : MinimizeButton.ac10c370 / .b20e3780) - la bordure
    -- (grande) est teinte, l'icone (petite) reste intacte
    { name = "DamageMeterSessionWindow1", allowBackground = true, unnamedDepth = 1, bigOnly = true, hookNamed = true, keepNamelessButtons = true },
    { name = "DamageMeterSessionWindow2", allowBackground = true, unnamedDepth = 1, bigOnly = true, hookNamed = true, keepNamelessButtons = true },
}

-- Compteur de diagnostic (visible via /puidark)
local darkTintCount = 0
-- dark-157 : SONDE de performance - derniere texture reellement
-- teinte par Tint (pas skipped par l'optimisation deja-noir) ;
-- le retint plein framerate des tooltips teste cette texture
-- (couleur + attachement) AVANT de lancer une passe complete
local lastTintedTexture = nil
-- sonde par entree : { tex, fr } de la passe precedente
local tooltipProbe = {}
local darkLastError = nil

-- Hooks SetVertexColor sur textures : le client ou un addon peut
-- recolorer une bordure deja teinte (ex. le header du damage meter
-- se repeint a chaque rafraichissement de donnees) ; le hook
-- re-noircit instantanement, la boucle 1 Hz ne sert alors plus que
-- de filet de securite
-- CLES FAIBLES : les textures mortes (frames recreees par le
-- client : menus, PRD par combat...) et leurs closures de hook
-- sont collectees automatiquement - sinon chaque recreation
-- laissait une entree orpheline et la table croissait sans
-- limite sur les longues sessions
local vertexHooked = setmetatable({}, { __mode = "k" })
-- dark-158 : parametre aggressive (entry.hookSetters) - les hooks
-- de CHANGEMENT DE CONTENU (SetAtlas/SetTexture/SetColorTexture/
-- SetGradient/SetGradientAlpha) ne doivent etre installes QUE
-- pour les entrees dont l'art est repose par le jeu pour RECOLORER
-- (tooltips, target/focus). Pour les autres (PRD, points de
-- combo), le jeu change la texture pour AFFICHER UN CONTENU
-- legitime (etats charges des points) : le re-noircissement
-- systematique noircissait les points de combo de la barre
-- personnelle (retour BG Arathi : points noirs, reparable par
-- reload, course de timing a la creation - l'icone teinte puis
-- re-posee par le jeu echappait a la teinte avant dark-146,
-- elle est desormais re-noircie par les hooks)
local function HookTextureVertex(tex, aggressive)
    if not tex or vertexHooked[tex] then return end
    -- marquee AVANT l'essai pour ne pas repeter un echec a chaque
    -- passage ; si le hook echoue (client qui refuse les objets
    -- texture), on n'insiste pas et la boucle reste le filet de
    -- securite
    vertexHooked[tex] = "hooked"
    -- garde commune anti-recoloration : declenchee par SetVertexColor
    -- direct OU par un changement de texture (dark-146 : sur ce
    -- client retail-like, la bordure des tooltips est coloree par
    -- QUALITE d'objet via SetTexture/SetAtlas d'un art pre-colore
    -- - les tooltips d'AH clignotaient entre la couleur de rarete
    -- et notre noir, le hook SetVertexColor seul ne voyait rien)
    local function reblack()
        if vertexHooked[tex] == "applying" then return end
        if db and db.darkBorders then
            vertexHooked[tex] = "applying"
            pcall(tex.SetVertexColor, tex, 0, 0, 0)
            vertexHooked[tex] = "hooked"
        end
    end
    local okh = pcall(function()
        hooksecurefunc(tex, "SetVertexColor",
            function(self, r)
                -- un hook de methode recoit self en premier ; r est
                -- la composante ROUGE (nil si appel anormal) ; on ne
                -- re-noircit que si une couleur non noire est posee
                if type(r) == "number" and r > 0 then reblack() end
            end)
    end)
    -- dark-158 : conditionnes au parametre aggressive
    local okh2, okh3, okh4, okh5, okh6 =
        true, true, true, true, true
    if aggressive then
        okh2 = pcall(function()
            hooksecurefunc(tex, "SetAtlas",
                function()
                    -- n'importe quel atlas repose = art potentiellement
                    -- pre-colore, on re-noircit systematiquement
                    reblack()
                end)
        end)
        okh3 = pcall(function()
            hooksecurefunc(tex, "SetTexture",
                function()
                    -- n'importe quelle texture repose = art
                    -- potentiellement pre-colore, on re-noircit
                    -- systematiquement
                    reblack()
                end)
        end)
    -- dark-151 : le FOND de la tooltip clignotait (retour sac, bloc
    -- 'remplacement' recalcule en boucle) alors que la bordure tenait
    -- - le fond est repose par SetColorTexture / SetGradient, des
    -- methodes SEPAREES de SetTexture (fonctions C distinctes, le
    -- hook SetTexture ne les voit pas) : le fond dorait jusqu'a la
    -- prochaine passe periodique -> flash a chaque recalcul
        okh4 = pcall(function()
            hooksecurefunc(tex, "SetColorTexture",
                function()
                    reblack()
                end)
        end)
        okh5 = pcall(function()
            hooksecurefunc(tex, "SetGradient",
                function()
                    reblack()
                end)
        end)
        -- dark-153 : SetGradientAlpha - l'ancienne API de degrade des
    -- clients classiques, utilisee pour le fond des tooltips ; le
    -- rythme du clignotement suivait la frequence de NOS passes
    -- (preuve utilisateur : 500 ms -> 150 ms = flicker accelere),
    -- donc le jeu repeignait par un chemin qu'aucun hook ne voyait
        okh6 = pcall(function()
            hooksecurefunc(tex, "SetGradientAlpha",
                function()
                    reblack()
                end)
        end)
    end
    -- seul le hook PRIMAIRE decide du marquage : un accesoire
    -- absent (API retail vs classique selon la texture) ne doit
    -- jamais desactiver les autres, deja installes sur l'objet
    if not okh then
        vertexHooked[tex] = "failed"
    end
end

local function DarkenFrameTextures(fr, depth, entry)
    if not fr or not fr.GetRegions then return end
    local unnamedDepth = entry.unnamedDepth or 1

    -- Premiere passe : separer nommees et sans nom. Pour les auras,
    -- si la frame possede une region nommee "Icon" (bouton d'aura),
    -- on releve le frame level maximal de TOUTES ses textures :
    -- l'icone est dessinee en dessous du calque/gloss du sommet
    local named, unnamed = {}, {}
    local ok, regions = pcall(function() return { fr:GetRegions() } end)
    if not ok or not regions then return end
    local hasNamedIcon = false
    local maxLevel = nil
    local allTex = {}
    for _, region in ipairs(regions) do
        if region.IsObjectType and region:IsObjectType("Texture") then
            allTex[#allTex + 1] = region
            local okrn, rn = pcall(region.GetName, region)
            if not okrn or type(rn) ~= "string" then rn = "" end
            if type(rn) ~= "string" then rn = "" end
            if rn == "" then
                unnamed[#unnamed + 1] = region
            else
                named[#named + 1] = { region = region, rn = rn }
                if rn:find("Icon", 1, true) then
                    hasNamedIcon = true
                end
            end
        end
    end
    if entry.topLevelIsContent and hasNamedIcon then
        for _, region in ipairs(allTex) do
            local okl, lvl = pcall(region.GetFrameLevel, region)
            if okl and type(lvl) == "number" then
                if not maxLevel or lvl > maxLevel then
                    maxLevel = lvl
                end
            end
        end
    end

    local function Tint(region)
        if db.darkBorders then
            -- OPTIMISATION : si la texture est deja noire, on ne
            -- rappelle pas SetVertexColor (les appels API en masse
            -- etaient le principal poste CPU)
            local okc, cr, cg, cb = pcall(region.GetVertexColor, region)
            if okc and cr == 0 and cg == 0 and cb == 0 then
                darkTintCount = darkTintCount + 1
                return
            end
            -- Icones protegees par fileID (roles, fleches, ready check)
            local okp, tid = pcall(region.GetTexture, region)
            if okp and type(tid) == "number"
                and DARK_PROTECT_FILEIDS[tid] then
                darkTintCount = darkTintCount + 1
                return
            end
            -- logo de faction du cadre joueur : MEME fileID que
            -- l'art du cadre (8036209) mais instance petite
            -- (< 50 px, logo 38x38 ; etat transitoire 0x0) - la
            -- boucle teignait le logo a sa creation (taille 0)
            -- puis il grossissait en restant noir ; on protege
            -- toutes ses petites instances
            if okp and type(tid) == "number" and tid == 8036209 then
                local okS, tw = pcall(region.GetWidth, region)
                -- dark-145 : entry.protectFactionCrest - le LOGO du
                -- lancement de BG (TimerTracker) est une GRANDE
                -- instance du blason (8036209) : la garde < 50 px ne
                -- jouait pas et le logo etait teint ; pour cette
                -- entree, TOUTES les instances du blason sont
                -- protegees (l'art de bordure du popup est un autre
                -- fileID, aucune collision)
                if okS and type(tw) == "number"
                    and (tw < 50 or entry.protectFactionCrest) then
                    darkTintCount = darkTintCount + 1
                    return
                end
            end
            pcall(region.SetVertexColor, region, 0, 0, 0)
            lastTintedTexture = region
        else
            region:SetVertexColor(1, 1, 1)
        end
        darkTintCount = darkTintCount + 1
    end

    -- Textures NOMMEES : teintees sauf mot-cle exclu ("Background"
    -- peut etre leve pour certains elements ; l'icone nommee "Icon"
    -- est toujours protegee ici)
    for _, item in ipairs(named) do
        local tint = true
        for _, kw in ipairs(DARK_EXCLUDES) do
            if kw == "Background" and entry.allowBackground then
                -- exclusion "Background" levee pour cet element
            elseif kw == "Timer" and entry.allowTimer then
                -- exclusion "Timer" levee pour cet element
                -- (dark-136, TimerTracker : TOUTES les textures du
                -- popup portent "Timer" dans leur nom, la bordure
                -- TimerTrackerTimer1Border n'etait JAMAIS teinte)
            elseif kw == "PVP" and entry.allowPVP then
                -- exclusion "PVP" levee pour cet element
                -- (dark-139, PVPReadyDialog : TOUTES les textures de
                -- ce popup portent "PVP" dans leur nom -> la bordure
                -- dorree n'etait jamais teinte)
            elseif kw == "Status" and entry.allowTimer then
                -- exclusion "Status" AUSSI levee par allowTimer
                -- (dark-138) : TimerTrackerTimer1StatusBarBorder
                -- contient "Status" AVANT "Timer" dans la liste ->
                -- l'exclusion gagnait avant meme le lever dark-136 ;
                -- le FILL du decompte reste protege par la garde
                -- dediee GetStatusBarTexture
            elseif item.rn:find(kw, 1, true) then
                tint = false
                break
            end
        end
        -- entry.namedExcludes : exclusions nommees propres a cette
        -- entree ; utilise pour les ressources personnelles : les
        -- textures nommees y sont FONCTIONNELLES (indicateurs de
        -- classe charges, feedback, perte de vie temporaire) et
        -- ne doivent pas etre teintes
        if tint and entry.namedExcludes then
            for _, kw in ipairs(entry.namedExcludes) do
                if item.rn:find(kw, 1, true) then
                    tint = false
                    break
                end
            end
        end
        if tint then
            Tint(item.region)
            -- entry.hookNamed : hook anti-recoloration instantane
            -- (pcall : une entree defectueuse ne doit JAMAIS tuer
            -- la passe dark entiere)
            if entry.hookNamed then
                pcall(HookTextureVertex, item.region,
                    entry.hookSetters)
            end
        end
    end

    -- Remplissage des StatusBar : la texture officielle du fill
    -- (GetStatusBarTexture) n'est JAMAIS une bordure - on la protege
    -- systematiquement (barre de vie verte, energie, mana...) pour
    -- ne teinter que les bordures des barres
    local sbFill = nil
    if fr.IsObjectType then
        local oko, isSB = pcall(fr.IsObjectType, fr, "StatusBar")
        if oko and isSB then
            local oks, t = pcall(fr.GetStatusBarTexture, fr)
            if oks and t then sbFill = t end
        end
    end

    -- Textures SANS NOM : l'art d'habillage du client. Sur un bouton
    -- d'aura, une texture posee au sommet (frame level maximal) est
    -- le calque qui masquerait l'icone : on ne la teint PAS ; les
    -- textures en dessous (la vraie bordure) sont teintes.
    for _, region in ipairs(unnamed) do
        -- entry.tintFileIds : ciblage par fileID - SEULES ces
        -- textures sont teintes, a N'IMPORTE QUELLE profondeur
        -- (depasse la limite unnamedDepth) ; toutes les autres
        -- textures sans nom restent intactes. Utilise pour les
        -- orbes de ressources de classe, dont l'art (fileID 4902602
        -- et 8474117, trace /puitrace) vit plus profond que la
        -- limite et dont l'etat charge (fileID 137012, jaune) doit
        -- rester colore
        local isTarget = false
        if entry.tintFileIds then
            local okp, t = pcall(region.GetTexture, region)
            -- PORTE DE TAILLE (dark-92) : sur ComboFrame, les
            -- textures d'etat du point charge partagent le MEME
            -- fileID que les anneaux (preuve [combo-noires]) mais
            -- en petites instances (13-25 px) ; l'anneau fait
            -- 43x43. fileIdMinSize limite la teinte (et le hook)
            -- aux instances assez grandes = les anneaux seulement
            local sizeOk = true
            if entry.fileIdMinSize then
                local okS, tw = pcall(region.GetWidth, region)
                sizeOk = okS and type(tw) == "number"
                    and tw >= entry.fileIdMinSize
            end
            -- garde TAINT (dark-161, erreur ligne 1811) : le
            -- fileID peut etre une CLE SECRETE - indexer la table
            -- avec jetait "attempted to index a table that cannot
            -- be indexed with secret keys" et tuait la passe ; le
            -- type() passe sur une valeur secrete, seule l'indexation
            -- est interdite -> pcall, une cle secrete = non-ciblee
            local okT, hit = pcall(function()
                return entry.tintFileIds[t] == true
            end)
            if okp and sizeOk and type(t) == "number"
                and okT and hit
                and region ~= sbFill then
                isTarget = true
            end
        end
        if entry.fileIdOnly and not isTarget then
            -- entree en mode "fileID uniquement" : aucune texture
            -- sans nom n'est teinte SAUF celles ciblees par
            -- entry.tintFileIds (mecanisme valide sur la PRD dont
            -- le remplissage rouge reste visible)
        elseif not isTarget and depth > unnamedDepth then
            -- trop profond : interieurs, on ne touche pas
        elseif not isTarget and region == sbFill then
            -- remplissage officiel de la barre : protege
        else
            -- pcall (dark-150) : une erreur dans la detection
            -- (objet secret, taint) ne doit JAMAIS abortir la passe
            -- entiere - repli prudent : texture traitee comme
            -- contenu (non teinte)
            local okct, content = pcall(IsContentTexture, region,
                not entry.noShapeCheck, false)
            if not okct then content = true end
            -- entry.excludeKeywords : les textures sans nom d'une
            -- frame dont le NOM contient un de ces mots restent
            -- intactes (ex. ToggleButton du panneau raid, dont l'art
            -- 16x35 porte le meme fileID que l'art du panneau : le
            -- fileID seul ne peut pas les separer)
            if not content and entry.excludeKeywords then
                local okpn, pn = pcall(function()
                    return fr:GetName()
                end)
                if okpn and type(pn) == "string" then
                    for _, kw in ipairs(entry.excludeKeywords) do
                        if pn:find(kw, 1, true) then
                            content = true
                            break
                        end
                    end
                end
            end
            -- entry.bigOnly : teinter les GRANDES textures sans nom
            -- (art de bordure, taille du bouton) ET les bandes de
            -- bordure fines mais longues (edges NineSlice, ex. 200x10) ;
            -- seules les petites icones carrees (petites dans les
            -- DEUX dimensions) restent protegees
            if entry.bigOnly and not content then
                local okS, tw, th = pcall(function()
                    return region:GetWidth(), region:GetHeight()
                end)
                if okS and type(tw) == "number" and type(th) == "number" then
                    local big = tw >= 26 and th >= 26
                    local strip = (tw >= 24 and th < 20)
                        or (th >= 24 and tw < 20)
                    if not (big or strip) then
                        content = true
                    end
                end
            end
            if not content and maxLevel then
                local okl, lvl = pcall(region.GetFrameLevel, region)
                if okl and type(lvl) == "number" and lvl >= maxLevel then
                    content = true
                end
            end
            -- cible tintFileIds : force la teinte quel que soit le
            -- verdict des filtres (taille, profondeur, forme) ;
            -- comportement ADDITIF - les textures non ciblees
            -- gardent leur traitement d'origine (bordures de
            -- barres, etc.)
            if isTarget then
                content = false
            end
            -- dark-163 : entry.protectFileIds - ces fileIDs sont
            -- du CONTENU, jamais teints (kit d'orbe des points de
            -- combo ; pcall : 4e forme du taint, les CLES secretes
            -- font jeter l'indexation)
            if not content and entry.protectFileIds then
                local okpt, pt = pcall(region.GetTexture, region)
                if okpt and type(pt) == "number" then
                    local okPI, hitPI = pcall(function()
                        return entry.protectFileIds[pt] == true
                    end)
                    if okPI and hitPI then
                        content = true
                    end
                end
            end
            if not content then
                Tint(region)
                -- entry.hookUnnamed : hook anti-recoloration sur les
                -- textures SANS NOM (ex. orbes de la PRD : leur
                -- pulsation re-pose la couleur a chaque frame, la
                -- boucle 1 Hz perd la course ; le hook re-noircit
                -- instantanement)
                if entry.hookUnnamed then
                    pcall(HookTextureVertex, region,
                        entry.hookSetters)
                end
            end
        end
    end
end

-- Bordures NineSlice modernes des fenetres (client retail-like) :
-- ces fenetres exposent SetBorderColor(r, g, b, a). On l'applique
-- a chaque passage et on hook pour contrer les re-colorations du
-- client (technique vue dans l'addon DarkMode concurrent).
local borderColorHooked = setmetatable({}, { __mode = "k" })
local function DarkenModernBorder(fr)
    if not fr or type(fr.SetBorderColor) ~= "function" then return end
    if db and db.darkBorders then
        pcall(fr.SetBorderColor, fr, 0, 0, 0, 1)
        if not borderColorHooked[fr] then
            borderColorHooked[fr] = true
            pcall(function()
                hooksecurefunc(fr, "SetBorderColor", function(self, r)
                    if db and db.darkBorders and type(r) == "number"
                        and r > 0 then
                        self:SetBorderColor(0, 0, 0, 1)
                    end
                end)
            end)
        end
    end
end

local function DarkenFrameDeep(fr, depth, maxDepth, entry)
    if not fr or (depth or 0) > (maxDepth or 0) then return end
    DarkenModernBorder(fr)
    DarkenFrameTextures(fr, depth, entry)
    local ok, children = pcall(function() return { fr:GetChildren() } end)
    if ok and children then
        for _, child in ipairs(children) do
            -- garde TAINT (dark-142, trace TradeFrame) : certaines
            -- frames SECRETES font JETER GetName() (objet interdit
            -- au code d'addon) au lieu de renvoyer nil - l'appel
            -- direct faisait planter toute la passe dark a l'ouverture
            -- de l'echange. pcall systematique + garde de type : sur
            -- ce client, d'autres widgets renvoient un nom non-string
            local okcn, cn = pcall(child.GetName, child)
            if not okcn or type(cn) ~= "string" then cn = "" end
            local skip = false
            -- BOUTONS DE MINIMISATION : jamais teints, quel que
            -- soit descendButtons (trace fstack : QuestObjectiveTracker.
            -- Header.MinimizeButton / ProfessionsRecipeTracker.Header.
            -- MinimizeButton et leurs 2 textures sans nom - l'icone
            -- doit rester intacte dans tous les modules du traqueur)
            if cn:find("Minimize", 1, true) then
                skip = true
            end
            -- entry.skipNameless (dark-129, StackSplitFrame) : ne
            -- JAMAIS descendre dans les frames SANS NOM de cette
            -- entree. Trace fstack : StackSplitFrame.OkayButton/
            -- CancelButton (art rouge OkayButton.Middle) - leurs
            -- noms sont SECRETS (taint) donc vus "sans nom", trop
            -- larges (> 34 px) pour la garde des petits boutons,
            -- et aucune exclusion par nom ne peut jouer ; la descente
            -- teignait leur art. Le drapeau coupe TOUTE descente sans
            -- nom pour l'entree : les textures de la racine et des
            -- enfants NOMMES restent teintees normalement
            if entry.skipNameless and cn == "" then
                skip = true
            end
            -- entry.skipDescendKeywords (dark-132, MerchantFrame) :
            -- ne pas descendre dans les frames dont le NOM contient
            -- un de ces mots - ex. "Inset" pour garder la zone de
            -- CONTENU du marchand (liste d'objets) dans son etat
            -- d'origine (parchemin clair, texte naturel) : seuls le
            -- header, la bordure et le bas restent teintes
            if not skip and cn ~= ""
                and entry.skipDescendKeywords then
                for _, kw in ipairs(entry.skipDescendKeywords) do
                    if cn:find(kw, 1, true) then
                        skip = true
                        break
                    end
                end
            end
            -- GARDE SANS NOM (dark-94, ETENDUE dark-96) : sur ce
            -- client, le nom de certains boutons est INACCESSIBLE
            -- en Lua (valeur secrete du taint) - preuves : /puistate
            -- et /puitrace ne trouvent ni le Header du traqueur ni
            -- ses boutons ; meme phenomene sur la croix des bulles
            -- (fstack : ItemRefTooltip.CloseButton + 2 textures sans
            -- nom, teintees en noir). Les verrous PAR NOM ci-dessus
            -- et dans DARK_SKIP_DESCEND ("CloseButton", dark-85) ne
            -- peuvent donc JAMAIS jouer pour ces boutons.
            -- REGLE : pour toute entree SANS descendButtons (les
            -- tooltips et la plupart des fenetres) et pour les
            -- entrees minimizeGuard du traqueur, on ignore tout
            -- PETIT bouton SANS NOM (<= 34 px) : son icone (croix
            -- de fermeture, bouton minimiser) reste intacte. Les
            -- entrees descendButtons (ex. QuickJoinToastButton) ne
            -- sont PAS touchees : leurs sous-boutons gardent leur
            -- traitement d'origine
            -- keepNamelessButtons : EXEMPTION - le bouton
            -- minimiser du damage meter est lui aussi sans nom sur
            -- ce client, et c'est POUR LUI que bigOnly existe (sa
            -- bordure, grande, doit etre teinte) ; les entrees
            -- DamageMeterSessionWindow gardent donc leur descente
            -- d'origine dans les boutons sans nom
            if (entry.minimizeGuard
                or not entry.descendButtons)
                and not entry.keepNamelessButtons
                and cn == "" then
                local okb2, isBtn2 =
                    pcall(child.IsObjectType, child, "Button")
                if okb2 and isBtn2 then
                    local okS2, cw, ch = pcall(function()
                        return child:GetWidth(), child:GetHeight()
                    end)
                    if okS2 and type(cw) == "number"
                        and type(ch) == "number"
                        and cw <= 34 and ch <= 34 then
                        skip = true
                    end
                end
            end
            -- entry.descendButtons : autorise la descente dans les
            -- enfants contenant "Button" (ex. QuickJoinToastButton,
            -- dont les bordures des sous-boutons FriendsButton /
            -- QueueButton doivent etre teintes)
            for _, kw in ipairs(DARK_SKIP_DESCEND) do
                if cn:find(kw, 1, true) then
                    if kw == "Button" and entry.descendButtons then
                        -- descente autorisee pour cette entree
                    elseif kw == "Bar" and entry.descendBars then
                        -- descente autorisee (ex. TitleBar d'un panneau)
                    else
                        skip = true
                        break
                    end
                end
            end
            if not skip then
                DarkenFrameDeep(child, depth + 1, maxDepth, entry)
            end
        end
    end
end

-- Reglages appliques a toutes les infobulles detectees
local TOOLTIP_ENTRY = {
    name = "Tooltips",
    allowBackground = true,
    unnamedDepth = 2,
    -- dark-143 : clignotement de la tooltip d'item sur l'AH (retour
    -- utilisateur) - quelque chose recolore la bordure en continu
    -- (probable bordure coloree par la qualite de l'objet) et la
    -- passe periodique re-noircissait a chaque intervalle -> flash
    -- visible. hookNamed : les textures NOMMEES de la tooltip sont
    -- toutes hook SetVertexColor, le re-noircissement est INSTANTANE
    -- (meme frame), plus de flash. Ne concerne que les tooltips,
    -- la recoloration par le jeu reste possible pour le reste.
    hookNamed = true,
    -- dark-145 : la tooltip de COMPARAISON (objet equipe, passee
    -- par cette meme entree : le scan couvre toute frame "Tip")
    -- continuait de clignoter - sa bordure recoloree par l'AH est
    -- SANS NOM, hookNamed ne la couvrait pas ; hookUnnamed re-noircit
    -- aussi les textures sans nom, instantanement
    hookUnnamed = true,
}

-- Teinte TOUTES les infobulles existantes : discovery automatique
-- dans _G des frames dont le nom contient "Tip" (couvre GameTooltip,
-- ItemRef, Shopping, et les infobulles creees a la volee comme
-- celles des buffs des cadres d'unite). Cache rafraichi toutes les
-- 0,5 s pour attraper une infobulle des sa creation au survol.
local tooltipCache, tooltipCacheTick = nil, 0
local tooltipHooked = {}
-- ATTENTION : renommee (etait "vertexHooked") - la double
-- declaration masquait la table des hooks d'objets pour tout le
-- code en dessous, /puistate lisait donc la mauvaise table
local tooltipVertexHooked = {}

-- Hook SetVertexColor sur les textures de bordure des tooltips :
-- le client re-applique une teinte doree en continu (a chaque
-- rafraichissement du tooltip) ; le hook la re-noircit
-- immediatement, sans attendre le prochain passage de la boucle.
local function HookTooltipTextures(fr, depth)
    if not fr or (depth or 0) > 2 then return end
    local ok, regions = pcall(function() return { fr:GetRegions() } end)
    if ok and regions then
        for _, r in ipairs(regions) do
            if r.IsObjectType and r:IsObjectType("Texture") then
                local okrn, rn = pcall(r.GetName, r)
                if not okrn or type(rn) ~= "string" then rn = "" end
                if type(rn) ~= "string" then rn = "" end
                -- on ne touche pas les barres (vie dans le tooltip)
                -- ni les icones : uniquement l'art de bordure/fond
                if not rn:find("Bar", 1, true)
                    and not rn:find("Icon", 1, true) then
                    -- OPTIMISATION : on ne hook que les textures
                    -- NOMMEES ; les cles tostring() des textures sans
                    -- nom s'accumulaient sans limite au fil des
                    -- recreations des tooltips dynamiques
                    local key = rn
                    if key ~= ""
                        and not tooltipVertexHooked[key] then
                        local hooked = pcall(function()
                            hooksecurefunc(r, "SetVertexColor",
                                function(self, red)
                                    -- garde : red > 0 = teinte doree
                                    -- posee par le client ; notre noir
                                    -- (red = 0) ne re-declenche pas
                                    if db and db.darkBorders
                                        and type(red) == "number"
                                        and red > 0 then
                                        self:SetVertexColor(0, 0, 0)
                                    end
                                end)
                        end)
                        if hooked then
                            tooltipVertexHooked[key] = true
                        end
                    end
                end
            end
        end
    end
    local okc, kids = pcall(function() return { fr:GetChildren() } end)
    if okc and kids then
        for _, c in ipairs(kids) do
            -- BUGFIX dark-85 (trace : ItemRefTooltip.CloseButton) :
            -- contrairement a la boucle dark, cette recursion
            -- n'appliquait AUCUNE exclusion - elle descendait dans
            -- les boutons et hookait leurs textures (le X de
            -- fermeture, nommee par un hash client) ; le hook
            -- re-noircissait le bouton a chaque recoloration du
            -- client. On saute desormais les enfants nommes
            -- "Button"/"Close", comme le fait la boucle dark
            local okcbn, cbn = pcall(c.GetName, c)
            if not okcbn or type(cbn) ~= "string" then cbn = "" end
            if type(cbn) ~= "string" then cbn = "" end
            if not cbn:find("Button", 1, true)
                and not cbn:find("Close", 1, true) then
                HookTooltipTextures(c, (depth or 0) + 1)
            end
        end
    end
end

-- Dernier recours pour les tooltips que le client re-teint en or
-- en continu (GameTooltip et AddonTooltip en survol d'aura) : on
-- recouvre leur bordure par notre propre bordure noire, dessinee
-- PAR-DESSUS. Le client peut repeindre dessous autant qu'il veut,
-- l'or n'est plus visible.
-- dark-156 : retour a la liste ORIGINALE - les bandes noires
-- overlay (jusqu'a 18 px AUTOUR de la tooltip) ne s'etaient JAMAIS
-- dessinees sur ce client (la passe tooltip etait morte, dark-154
-- l'a reveillee : retour utilisateur "bordures noires
-- preeminentes qui cachent du contenu de jeu"). Elles ne servent
-- que si la bordure moteur transpare l'or, cas ABSENT ici : la
-- bordure est noircie par teinte des textures + hooks. Le combat
-- du fond est gagne par le RETINT PLEIN FRAMERATE (dark-155),
-- pas par les bandes
local DARK_TOOLTIP_OVERLAY = {
    ["AddonTooltip"] = true,
}
local tooltipOverlays = {}
local backdropHooked = {}
-- dark-154 : frames resolues par scan UIParent (les tooltips ne
-- sont pas dans _G sur ce client)
local tooltipResolved = {}

-- Notre backdrop de remplacement pour les tooltips dont la bordure
-- doree est dessinee par le MOTEUR du client (backdrop non teintable,
-- invisible dans GetRegions) : fond sombre, SANS bordure - le
-- contenu reste lisible, la dorure disparait completement.
local MY_TT_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    tile = false,
}

local function OverrideTooltipBackdrop(name, fr)
    pcall(function() fr:SetBackdrop(MY_TT_BACKDROP) end)
    pcall(function() fr:SetBackdropColor(0, 0, 0, 0.85) end)
    -- le client peut re-poser son backdrop dore a tout moment :
    -- on hook SetBackdrop pour re-poser le nÃ´tre immediatement
    -- apres (garde anti-recursion via le drapeau)
    if not backdropHooked[name] then
        backdropHooked[name] = true
        local applying = false
        pcall(function()
            hooksecurefunc(fr, "SetBackdrop", function(self)
                if db and db.darkBorders and not applying then
                    applying = true
                    pcall(function() self:SetBackdrop(MY_TT_BACKDROP) end)
                    pcall(function() self:SetBackdropColor(0, 0, 0, 0.85) end)
                    applying = false
                end
            end)
        end)
    end
end

local function EnsureTooltipOverlay(name, fr)
    local ov = tooltipOverlays[name]
    if ov then
        -- garde : une infobulle detruite puis recreee sous le meme
        -- nom (infobulles de buffs dynamiques) laissait un overlay
        -- MORT en cache - il ne s'affichait plus ; on ne reutilise
        -- que si son parent est bien l'infobulle actuelle
        local okp, parent = pcall(ov.GetParent, ov)
        if okp and parent == fr then
            return ov
        end
        tooltipOverlays[name] = nil
    end
    ov = CreateFrame("Frame", nil, fr)
    ov:SetFrameStrata("TOOLTIP")
    ov:SetFrameLevel(9000)
    ov:SetAllPoints(fr)
    ov:EnableMouse(false)
    -- Quatre bandes noires OPAQUES autour du tooltip. La texture de
    -- bordure standard possede des zones transparentes par ou
    -- transparaissait l'or du moteur : ici, des rectangles solides
    -- (WHITE8X8 teinte noir pur) sans le moindre pixel transparent.
    -- Couverture : de 18 px a l'exterieur a 8 px a l'interieur du
    -- bord du tooltip, ou se dessine la bordure doree du client.
    local function Strip()
        local s = CreateFrame("Frame", nil, ov)
        s:EnableMouse(false)
        -- dark-155 : SetBackdrop n'existe PAS sur ce client (API
        -- retiree cote retail, erreur "attempt to call a nil value"
        -- ligne 2171 qui tuait toute la passe tooltip a chaque
        -- appel) ; rectangle solide via TEXTURE teinte noir pur,
        -- compatible tous clients
        if s.SetBackdrop then
            s:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                tile = false,
            })
            s:SetBackdropColor(0, 0, 0, 1)
        else
            local t = s:CreateTexture(nil, "BACKGROUND")
            t:SetAllPoints(s)
            pcall(function()
                t:SetTexture("Interface\\Buttons\\WHITE8X8")
            end)
            t:SetVertexColor(0, 0, 0, 1)
        end
        return s
    end
    local top = Strip()
    top:SetPoint("TOPLEFT", fr, "TOPLEFT", -18, 18)
    top:SetPoint("TOPRIGHT", fr, "TOPRIGHT", 18, 18)
    top:SetHeight(26)
    local bottom = Strip()
    bottom:SetPoint("BOTTOMLEFT", fr, "BOTTOMLEFT", -18, -18)
    bottom:SetPoint("BOTTOMRIGHT", fr, "BOTTOMRIGHT", 18, -18)
    bottom:SetHeight(26)
    local left = Strip()
    left:SetPoint("TOPLEFT", fr, "TOPLEFT", -18, 18)
    left:SetPoint("BOTTOMLEFT", fr, "BOTTOMLEFT", -18, -18)
    left:SetWidth(26)
    local right = Strip()
    right:SetPoint("TOPRIGHT", fr, "TOPRIGHT", 18, 18)
    right:SetPoint("BOTTOMRIGHT", fr, "BOTTOMRIGHT", 18, -18)
    right:SetWidth(26)
    tooltipOverlays[name] = ov
    return ov
end

local function UpdateDarkTooltips()
    tooltipCacheTick = tooltipCacheTick + 1
    -- Re-scan complet de _G toutes les 10 s : les infobulles
    -- standard sont trouvees des le premier scan, seules les
    -- nouvelles frames tardees (hotels des ventes, etc.) attendent
    -- ce rafraichissement pour etre prises en charge
    if not tooltipCache or tooltipCacheTick >= 10 then
        tooltipCache = {}
        tooltipCacheTick = 0
        for k, v in pairs(_G) do
            if type(k) == "string" and k:find("Tip", 1, true)
                and type(v) == "table" and v.IsObjectType
                and pcall(v.IsObjectType, v, "Frame") then
                tooltipCache[#tooltipCache + 1] = k
            end
        end
        -- dark-154 : sur ce client les tooltips ne sont PAS dans
        -- _G (preuve /puidump find Tip : "aucune frame") - le scan
        -- ci-dessus ne trouvait JAMAIS les infobulles et toute la
        -- machinerie de cette fonction (hook SetBackdropBorderColor,
        -- override du backdrop + hook SetBackdrop) restait MORTE.
        -- Clignotement du fond (sac, bloc 'remplacement') : le jeu
        -- repeint le fond via SetBackdrop, qui RECREE les textures
        -- du fond - nos hooks poses sur les objets precedents
        -- mouraient avec eux, fond dore jusqu'a la prochaine
        -- retinte, quel que soit le rythme de nos passes. On
        -- resout les 4 tooltips par scan UIParent (comme le
        -- moteur principal) et on les ajoute au cache par nom
        local named = {
            "GameTooltip", "ItemRefTooltip",
            "ShoppingTooltip1", "ShoppingTooltip2",
            "ItemRefShoppingTooltip1", "ItemRefShoppingTooltip2",
        }
        local okk, kids = pcall(function()
            return { UIParent:GetChildren() }
        end)
        if okk and kids then
            local byName = {}
            for _, c in ipairs(kids) do
                local okn, cn = pcall(function()
                    return c:GetName()
                end)
                if okn and type(cn) == "string" then
                    byName[cn] = c
                end
            end
            for _, nm in ipairs(named) do
                if byName[nm] then
                    tooltipResolved[nm] = byName[nm]
                    tooltipCache[#tooltipCache + 1] = nm
                end
            end
        end
    end
    for _, name in ipairs(tooltipCache) do
        -- dark-154 : _G d'abord, resolution UIParent en repli
        local fr = _G[name] or tooltipResolved[name]
        if fr then
            -- OPTIMISATION : infobulle invisible = rien a faire ;
            -- les hooks restent en place pour le prochain affichage
            local oktv, ttvis = pcall(fr.IsVisible, fr)
            if oktv and ttvis then
                DarkenFrameDeep(fr, 0, 2, TOOLTIP_ENTRY)
                -- OPTIMISATION : l'installation des hooks ne se fait
                -- que pendant l'affichage (les textures presentes
                -- suffisent ; infobulle cachee = aucun travail)
                HookTooltipTextures(fr, 0)
            end
            -- Tooltips d'unite et d'auras : le client utilise l'API
            -- legacy SetBackdrop + SetBackdropBorderColor et peut
            -- re-appliquer la couleur doree a chaque rafraichissement
            -- (duree, cooldown...). On hook la fonction pour
            -- re-noircir immediatement toute couleur doree posee.
            if not tooltipHooked[name] and fr.SetBackdropBorderColor then
                tooltipHooked[name] = true
                pcall(function()
                    hooksecurefunc(fr, "SetBackdropBorderColor",
                        function(self, r)
                            -- garde : r > 0 = couleur doree posee par
                            -- le client ; notre noir (r = 0) ne
                            -- re-declenche pas le hook
                            if db and db.darkBorders
                                and type(r) == "number" and r > 0 then
                                self:SetBackdropBorderColor(0, 0, 0)
                            end
                        end)
                end)
            end
            if db.darkBorders then
                pcall(function() fr:SetBackdropBorderColor(0, 0, 0) end)
                pcall(function() fr:SetBackdropColor(0, 0, 0, 0.8) end)
                if DARK_TOOLTIP_OVERLAY[name] then
                    OverrideTooltipBackdrop(name, fr)
                    -- les tooltips contiennent des sous-frames imbriquees
                    -- (ex. GameTooltipTooltip) qui ont leur PROPRE
                    -- backdrop moteur - c'est potentiellement elle qui
                    -- dessine la bordure doree visible
                    local okc, kids = pcall(function()
                        return { fr:GetChildren() }
                    end)
                    if okc and kids then
                        for _, c in ipairs(kids) do
                            local okcn2, cn = pcall(c.GetName, c)
                            if not okcn2 or type(cn) ~= "string" then cn = "" end
                            if type(cn) ~= "string" then cn = "" end
                            if cn:find("Tooltip", 1, true) then
                                OverrideTooltipBackdrop(name .. "." .. cn, c)
                            end
                        end
                    end
                    EnsureTooltipOverlay(name, fr):Show()
                end
            else
                -- or standard du client (restauration)
                pcall(function() fr:SetBackdropBorderColor(1, 0.82, 0) end)
                pcall(function() fr:SetBackdropColor(0, 0, 0, 0.8) end)
            end
        end
    end
end

-- Mode auras : collecte tous les boutons sous une frame racine
local function CollectAuraButtons(fr, out, depth)
    if not fr or (depth or 0) > 6 then return end
    local okb, isBtn = pcall(fr.IsObjectType, fr, "Button")
    if okb and isBtn then
        out[#out + 1] = fr
    end
    local ok, kids = pcall(function() return { fr:GetChildren() } end)
    if ok and kids then
        for _, c in ipairs(kids) do
            CollectAuraButtons(c, out, (depth or 0) + 1)
        end
    end
end

local function UpdateDarkAuras(entry)
    local root = _G[entry.name]
    if not root then return end
    local btns = {}
    CollectAuraButtons(root, btns, 0)
    for _, b in ipairs(btns) do
        local ok, nt = pcall(b.GetNormalTexture, b)
        if ok and nt then
            if db.darkBorders then
                -- OPTIMISATION : pas de re-teinte si deja noir
                -- (meme regle que Tint) ; le client ne recolore
                -- les auras qu'a leur apparition, la boucle ne
                -- sert qu'aux rattrapages
                local okc, cr, cg, cb = pcall(nt.GetVertexColor, nt)
                if okc and cr == 0 and cg == 0 and cb == 0 then
                    darkTintCount = darkTintCount + 1
                else
                    nt:SetVertexColor(0, 0, 0)
                    darkTintCount = darkTintCount + 1
                end
            else
                nt:SetVertexColor(1, 1, 1)
                darkTintCount = darkTintCount + 1
            end
        end
    end
end


-- Tooltip des auras (cadres d'unite) : le client expose une API
-- OFFICIELLE de style, AuraContainerInbound:SetTooltipNineSlice,
-- qui definit les couleurs de bordure et de fond de ce tooltip -
-- c'est elle qui permet d'obtenir la bordure noire qu'aucune
-- technique de frame Lua ne pouvait atteindre (dessin moteur).
-- ResetTooltipStyle restaure le style d'origine si on desactive.
local auraTooltipStyled = false
local function UpdateAuraTooltipStyle()
    local inbound = _G["AuraContainerInbound"]
    if not inbound or type(inbound.SetTooltipNineSlice) ~= "function" then
        return
    end
    if db and db.darkBorders then
        if not auraTooltipStyled then
            -- IMPORTANT : appel en syntaxe FONCTION (sans receiver) -
            -- la methode du client capture deja son conteneur, la
            -- syntaxe ":" passait la frame en 1er argument et
            -- l'appel echouait silencieusement
            local ok = pcall(inbound.SetTooltipNineSlice, {
                layoutName = "TooltipDefaultLayout",
                borderColor = CreateColor(0, 0, 0, 1),
                centerColor = CreateColor(0, 0, 0, 0.9),
            })
            if ok then
                auraTooltipStyled = true
            end
        end
    else
        if auraTooltipStyled
            and type(inbound.ResetTooltipStyle) == "function" then
            auraTooltipStyled = false
            pcall(function() inbound:ResetTooltipStyle() end)
        end
    end
end

-- Resolution d'une frame de DARK_FRAMES : d'abord _G (cas normal),
-- sinon recherche parmi les enfants directs d'UIParent - certaines
-- frames du client (ex. CompactRaidFrameManager) ne sont PAS
-- exposees en global mais portent bien leur nom (fstack). Les echecs
-- sont comptes et re-essayes a chaque passage des boucles
-- (5 Hz pour les fenetres de menu, 1 Hz pour le reste)
-- pour attraper les frames creees tardivement
local darkFrameCache = {}
local darkFrameFail = {}
local darkScanCache = nil
local darkScanCacheAt = 0
local function ResolveDarkFrame(entry)
    local fr = _G[entry.name]
    if fr then return fr end
    local cached = darkFrameCache[entry.name]
    if cached then
        local okn, cn = pcall(function() return cached:GetName() end)
        if okn and cn == entry.name then return cached end
        darkFrameCache[entry.name] = nil
    end
    local fails = (darkFrameFail[entry.name] or 0) + 1
    if fails < 50 then
        darkFrameFail[entry.name] = fails
        return nil
    end
    darkFrameFail[entry.name] = 0
    -- OPTIMISATION : un SEUL scan d'UIParent partage entre toutes
    -- les entrees manquantes, reconstruit au maximum toutes les
    -- 5 s (au lieu d'un scan par entree toutes les 2,5 s : avec
    -- 10+ sacs absents en mode combine, c'etait un poste notable)
    if not darkScanCache
        or (GetTime() - darkScanCacheAt) > 5 then
        darkScanCache = {}
        darkScanCacheAt = GetTime()
        local ok, kids = pcall(function()
            return { UIParent:GetChildren() }
        end)
        if ok and kids then
            for _, c in ipairs(kids) do
                local okn, cn = pcall(function()
                    return c:GetName()
                end)
                if okn and type(cn) == "string" and cn ~= "" then
                    darkScanCache[cn] = c
                end
            end
        end
    end
    local found = darkScanCache[entry.name]
    if found then
        darkFrameCache[entry.name] = found
        return found
    end
    return nil
end

local onShowHooked = {}

-- Fenetres de menu : suivi de "fraicheur". Le client cree le
-- contenu de ces fenetres PARESSEUSEMENT a la premiere ouverture
-- (NineSlice, pages) : le hook OnShow tire trop tot. Des qu'une
-- fenetre de menu devient visible, on la teint IMMEDIATEMENT a
-- chaque tick (5 Hz) pendant 0,6 s pour rattraper le contenu
-- cree en retard, puis elle ne coute plus rien (compteur = 0)
local menuFresh = {}
local function UpdateMenuFreshness()
    if not (db and db.darkBorders) then return end
    for _, entry in ipairs(DARK_FRAMES) do
        if entry.unnamedDepth == -1 then
            local fr = ResolveDarkFrame(entry)
            if fr then
                local okv, vis = pcall(fr.IsVisible, fr)
                if okv and vis then
                    local fresh = menuFresh[entry.name]
                    if fresh == nil then
                        -- premiere apparition depuis l'ouverture :
                        -- demarrer la periode de teinte intensive
                        menuFresh[entry.name] = 3
                        fresh = 3
                    end
                    if fresh > 0 then
                        menuFresh[entry.name] = fresh - 1
                        pcall(function()
                            DarkenFrameDeep(fr, 0, 4, entry)
                        end)
                    end
                else
                    -- fenetree fermee : reinitialise le compteur
                    menuFresh[entry.name] = nil
                end
            end
        end
    end
end

local function UpdateDarkFrames()
    darkTintCount = 0
    local ok, err = pcall(function()
        for _, entry in ipairs(DARK_FRAMES) do
            if entry.auraMode then
                UpdateDarkAuras(entry)
            else
                local fr = ResolveDarkFrame(entry)
                if fr then
                    -- profondeur de traversÃ©e : 4 par defaut,
                    -- configurable par entree (les ressources de
                    -- classe de la PRD vivent a 5-6 niveaux)
                    local maxDepth = entry.maxDepth or 4
                    -- Fenetres de menu (unnamedDepth = -1) : hook
                    -- OnShow installe des le chargement - a la
                    -- premiere ouverture apres un reload, la teinte
                    -- est appliquee IMMEDIATEMENT au lieu d'attendre
                    -- le prochain passage de la boucle (2 Hz)
                    if entry.unnamedDepth == -1
                        and not onShowHooked[entry.name] then
                        onShowHooked[entry.name] = true
                        pcall(function()
                            fr:HookScript("OnShow", function(self)
                                if db and db.darkBorders then
                                    DarkenFrameDeep(self, 0,
                                        maxDepth, entry)
                                end
                            end)
                        end)
                    end
                    -- dark-152 : RETINTE RAPIDE pendant l'affichage
                    -- (flag entry.fastRetint, tooltips). Le recalcul
                    -- du bloc 'remplacement' (sac, piece d'ensemble)
                    -- ne declenche NI OnShow NI les hooks de setters
                    -- - le jeu repose le fond entre deux passages de
                    -- la boucle lente et la passe suivante le
                    -- re-noircissait ~0.5 s plus tard : clignotement
                    -- du fond (bordure stable, tenue par les hooks).
                    -- Re-teinte toutes les 150 ms tant que visible :
                    -- l'optimisation "deja noir -> skip" rend le cout
                    -- negligeable une fois le fond stabilise
                    if entry.fastRetint
                        and not onShowHooked[entry.name .. "_fast"] then
                        onShowHooked[entry.name .. "_fast"] = true
                        pcall(function()
                            fr:HookScript("OnUpdate",
                                function(self)
                                    if not (db and db.darkBorders) then
                                        return
                                    end
                                    -- dark-157 : SONDE au lieu d'une
                                    -- passe complete a chaque frame -
                                    -- pics a 80 Mo (retour utilisateur)
                                    -- car chaque passe reinstallait les
                                    -- 7 hooks sur les textures recreees
                                    -- par la repeinte du jeu. La sonde
                                    -- teste la texture teinte a la
                                    -- passe precedente : couleur
                                    -- (encore noire ?) et attachement
                                    -- (detachee = recree, la repeinte a
                                    -- eu lieu). ~4 pcall/frame, zero
                                    -- allocation ; la passe complete ne
                                    -- part QUE si le jeu a repeint
                                    local st = tooltipProbe[entry.name]
                                    local need = true
                                    if st and st.tex then
                                        local okp, par =
                                            pcall(st.tex.GetParent,
                                                st.tex)
                                        if okp and par == self then
                                            local okc, cr =
                                                pcall(st.tex.GetVertexColor,
                                                    st.tex)
                                            if okc
                                                and type(cr) == "number"
                                                and cr <= 0.02 then
                                                need = false
                                            end
                                        end
                                    end
                                    if need then
                                        lastTintedTexture = nil
                                        pcall(DarkenFrameDeep, self,
                                            0, maxDepth, entry)
                                        -- sonde : la texture teinte par
                                        -- la passe si elle vit encore,
                                        -- sinon la 1re REGION de la
                                        -- tooltip (varargs, aucune
                                        -- allocation) ; si la passe n'a
                                        -- rien teinte ET qu'aucune
                                        -- region ne convient, sonde nil
                                        -- -> plein framerate (comportement
                                        -- dark-155, cas de repli rare)
                                        local pt = lastTintedTexture
                                        if pt then
                                            local okp2, par2 =
                                                pcall(pt.GetParent, pt)
                                            if not (okp2 and par2 == self) then
                                                pt = nil
                                            end
                                        end
                                        if not pt then
                                            local okr, first =
                                                pcall(self.GetRegions, self)
                                            if okr
                                                and type(first) == "table"
                                                and first.GetVertexColor then
                                                local okp3, par3 =
                                                    pcall(first.GetParent,
                                                        first)
                                                if okp3 and par3 == self then
                                                    pt = first
                                                end
                                            end
                                        end
                                        tooltipProbe[entry.name] = {
                                            tex = pt,
                                            fr = self,
                                        }
                                    end
                                end)
                        end)
                    end
                    -- OPTIMISATION : on ne traverse que les frames
                    -- VISIBLES ; une fenetre fermee (carte, guildes,
                    -- collections...) ne coute plus rien
                    local okv, vis = pcall(fr.IsVisible, fr)
                    if okv and vis then
                        -- ISOLEMENT : chaque entree est protegee ; une
                        -- erreur sur l'une ne casse plus les suivantes
                        -- ni les tooltips
                        local oke, erre = pcall(DarkenFrameDeep,
                            fr, 0, maxDepth, entry)
                        if not oke then
                            darkLastError = tostring(erre)
                        end
                    end
                end
            end
        end
        UpdateDarkTooltips()
        -- Courrier (dark-122) : le bloc police blanche est RETIRE -
        -- la vraie cause de l'illisibilite etait le PAPIER A LETTRE
        -- (OpenStationeryBackgroundLeft/Right, textures nommees)
        -- noirci par la teinte : le texte naturel ressortait noir sur
        -- noir. Le papier est desormais EXCLU de la teinte (voir
        -- namedExcludes "Stationery" sur l'entree OpenMailFrame) : il
        -- reste parchemin clair, le texte garde sa couleur d'origine
    end)
    if not ok then
        darkLastError = tostring(err)
    end
    UpdateAuraTooltipStyle()
end

-- /puistate : diagnostic des textures d'orbe de la PRD ; pour
-- chaque texture cible (fileID connus) : nom, taille, couleur de
-- vertex ACTUELLE, et etat du hook anti-recoloration ("hooked" =
-- actif, "failed" = hooksecurefunc a echoue sur cet objet, nil =
-- jamais tente). Lance en combat, orbes visibles
-- fileID des anneaux d'orbes (partages par le scan /puistate
-- et les exclusions) ; INDEX par table : les nombres "secrets"
-- (taint WoW) ne passent pas la comparaison == mais passent
-- l'index de table
local DARK_RING_IDS = {
    [4902602] = true,
    [8474117] = true,
}

SLASH_PERSOISTATE1 = "/puistate"
SlashCmdList.PERSOISTATE = function(msg)
    -- v5 : /puistate <nom de frame> inspecte CETTE frame en
    -- detail (une ligne par texture, visible uniquement) ; sans
    -- argument : resume compact (le chat WoW tronque les longues
    -- sorties, tout doit tenir en peu de lignes)
    msg = (msg or ""):trim()
    if msg ~= "" then
        local target = _G[msg]
        if not target then
            print("|cffff0000[PersoUIForever]|r Frame introuvable : " .. msg)
            return
        end
        local n, noires, suspects = 0, 0, 0
        local function tscan(f, depth)
            if not f or depth > 7 or n > 60 then return end
            local okvis, vis = pcall(f.IsVisible, f)
            if okvis and not vis then return end
            local okr2, regions = pcall(function()
                return { f:GetRegions() }
            end)
            if okr2 and regions then
                for _, r in ipairs(regions) do
                    if n > 60 then return end
                    if r.IsObjectType and r:IsObjectType("Texture") then
                        local okp2, t = pcall(r.GetTexture, r)
                        local okw2, w, h = pcall(function()
                            return r:GetWidth(), r:GetHeight()
                        end)
                        local okv2, vr, vg, vb =
                            pcall(r.GetVertexColor, r)
                        local isNoire = okv2 and vr == 0 and vg == 0
                            and vb == 0
                        if isNoire then noires = noires + 1 end
                        n = n + 1
                        -- suspects : petites textures NOIRES (icone
                        -- indument teinte) ou textures claires de
                        -- taille logo (25-64) - SEULS le suspect
                        -- est imprime, le reste est agrege
                        local smallNoire = isNoire and okw2
                            and type(w) == "number" and w <= 64
                        local logoCand = not isNoire and okw2
                            and type(w) == "number"
                            and w >= 25 and w <= 64
                        if (smallNoire or logoCand) and suspects < 12 then
                            suspects = suspects + 1
                            print(string.format(
                                "|cffffd200[suspect]|r %s %sx%s %s (%.2f,%.2f,%.2f) h:%s",
                                tostring(t),
                                tostring(okw2 and math.floor(w)) or "?",
                                tostring(okw2 and math.floor(h)) or "?",
                                isNoire and "NOIRE" or "clair",
                                (okv2 and vr) or -1, (okv2 and vg) or -1,
                                (okv2 and vb) or -1,
                                tostring(vertexHooked[r])))
                        end
                    end
                end
            end
            local okc2, kids = pcall(function()
                return { f:GetChildren() }
            end)
            if okc2 and kids then
                for _, c in ipairs(kids) do
                    tscan(c, depth + 1)
                end
            end
        end
        tscan(target, 0)
        print(string.format(
            "|cff00ff00[PersoUIForever]|r %s : %d tex, %d noires, %d suspects listes",
            msg, n, noires, suspects))
        return
    end
    -- v3 : l'orbe beige n'est ni dans le sous-arbre de la PRD ni
    -- trouvable par un scan global (noye par les centaines de
    -- textures du traqueur de quetes). Nouvelle approche : FILTRE
    -- PAR POSITION - ne rapporter que les textures situees a moins
    -- de 250 px du centre de la PRD, la ou vivent les orbes
    local prd = _G["PersonalResourceDisplayFrame"]
    local pcx, pcy
    if prd then
        local okc, cx, cy = pcall(function()
            return prd:GetCenter()
        end)
        -- coordonnees ECRAN : centre * echelle effective - seul
        -- repere homogene entre frames d'echelles differentes
        local okss, ss = pcall(function()
            return prd:GetEffectiveScale()
        end)
        if okc and cx and cy and okss and ss and ss > 0 then
            pcx, pcy = cx * ss, cy * ss
            print(string.format(
                "|cff00ff00[PersoUIForever]|r Centre PRD (ecran) : %.0f,%.0f",
                pcx, pcy))
        end
    end
    if not pcx then
        print("|cffff0000[PersoUIForever]|r PRD introuvable ou invisible - lance la commande avec les barres affichees")
        return
    end
    local root = UIParent
    if not root then
        print("|cffff0000[PersoUIForever]|r UIParent introuvable")
        return
    end
    -- PARTIE 1 (deplacee ici) : ComboFrame d'abord - meme si
    -- le scan UIParent qui suit crashait, les donnees combo
    -- s'affichent toujours
    local combo = _G["ComboFrame"]
    if combo then
        local ccount, cnoires, cnoiresNommees = 0, 0, 0
        local clairs = {}
        local noiresList = {}
        local function cscan(f, depth)
            if not f or depth > 6 or ccount > 80 then return end
            local okvis, vis = pcall(f.IsVisible, f)
            if okvis and not vis then return end
            local okr2, regions = pcall(function()
                return { f:GetRegions() }
            end)
            if okr2 and regions then
                for _, r in ipairs(regions) do
                    if ccount > 80 then return end
                    if r.IsObjectType and r:IsObjectType("Texture") then
                        local okp2, t = pcall(r.GetTexture, r)
                        local okw2, w, h = pcall(function()
                            return r:GetWidth(), r:GetHeight()
                        end)
                        local okv2, vr, vg, vb =
                            pcall(r.GetVertexColor, r)
                        local okn2, rn = pcall(r.GetName, r)
                        if not okn2 or type(rn) ~= "string"
                            or rn == "" then rn = "(sans nom)" end
                        ccount = ccount + 1
                        local isNoire = okv2 and vr == 0 and vg == 0
                            and vb == 0
                        if isNoire then
                            cnoires = cnoires + 1
                            -- les noires NOMMEES sont les candidates
                            -- a l'exclusion (textures d'etat du point
                            -- charge noircies par erreur) ; on les
                            -- liste avec leur VRAI nom
                            cnoiresNommees = cnoiresNommees + 1
                            if #noiresList < 10 then
                                -- V2 : on liste AUSSI les sans nom -
                                -- leur fileID dira si elles partagent
                                -- celui des anneaux (4902602/8474117),
                                -- auquel cas seule la TAILLE peut les
                                -- separer
                                noiresList[#noiresList + 1] =
                                    string.format(
                                        "%s %s %sx%s h:%s",
                                        rn,
                                        tostring(t),
                                        tostring(okw2
                                            and math.floor(w)) or "?",
                                        tostring(okw2
                                            and math.floor(h)) or "?",
                                        tostring(vertexHooked[r]))
                            end
                        elseif #clairs < 8 then
                            clairs[#clairs + 1] = string.format(
                                "%s %sx%s (%.0f,%.0f,%.0f) h:%s",
                                tostring(t),
                                tostring(okw2 and math.floor(w)) or "?",
                                tostring(okw2 and math.floor(h)) or "?",
                                (okv2 and vr) or -1, (okv2 and vg) or -1,
                                (okv2 and vb) or -1,
                                tostring(vertexHooked[r]))
                        end
                    end
                end
            end
            local okc2, kids = pcall(function()
                return { f:GetChildren() }
            end)
            if okc2 and kids then
                for _, c in ipairs(kids) do
                    cscan(c, depth + 1)
                end
            end
        end
        local okcs, errcs = pcall(function()
            cscan(combo, 0)
        end)
        if not okcs then
            print("|cffff0000[erreur-combo]|r " .. tostring(errcs))
        end
        -- RESUME COMPACT : le chat WoW tronque les sorties longues
        print(string.format(
            "|cffffff00[combo]|r %d tex, %d noires, %d listees",
            ccount, cnoires, cnoiresNommees))
        if #noiresList > 0 then
            print("|cffffff00[combo-noires]|r "
                .. table.concat(noiresList, " | "))
        end
        if #clairs > 0 then
            print("|cffffff00[combo-clairs]|r "
                .. table.concat(clairs, " | "))
        end
    else
        print("|cffffd200[PersoUIForever]|r ComboFrame introuvable (hors combat ?)")
    end

    local count = 0
    local function scan(f, depth, chain)
        if not f or depth > 8 or count > 80 then return end
        -- VISIBLE uniquement : les textures des frames cachees
        -- (ex. ModelPreviewFrame) noient le scan ; les enfants
        -- d'une frame cachee ne peuvent pas etre a l'ecran
        local okvis, vis = pcall(f.IsVisible, f)
        if okvis and not vis then return end
        local okr, regions = pcall(function() return { f:GetRegions() } end)
        if okr and regions then
            for _, r in ipairs(regions) do
                -- BUGFIX dark-92 : les regions SECURISEES de ce
                -- client refusent TOUT usage de leurs valeurs
                -- ("secret number") - comparaison (erreur dark-90),
                -- index de table (erreur dark-91) ; traitement par
                -- region sous pcall : une region protegee est
                -- ignoree silencieusement, la sortie continue
                local okreg = pcall(function()
                    if r.IsObjectType and r:IsObjectType("Texture") then
                        local okp, t = pcall(r.GetTexture, r)
                        local okw, w, h = pcall(function()
                            return r:GetWidth(), r:GetHeight()
                        end)
                        local okv, vr, vg, vb =
                            pcall(r.GetVertexColor, r)
                        local isRing = false
                        if okp and type(t) == "number" then
                            isRing = DARK_RING_IDS[t]
                        end
                        if isRing then
                            count = count + 1
                            print(string.format(
                                "|cffffff00[etat]|r fileID:%s %.0fx%.0f couleur:%.2f,%.2f,%.2f parents:%s hook:%s",
                                tostring(t),
                                (okw and w) or 0, (okw and h) or 0,
                                (okv and vr) or -1,
                                (okv and vg) or -1,
                                (okv and vb) or -1,
                                tostring(chain),
                                tostring(vertexHooked[r])))
                        end
                    end
                end)
            end
        end
        local okc, kids = pcall(function() return { f:GetChildren() } end)
        if okc and kids then
            for _, c in ipairs(kids) do
                local okn3, cn = pcall(function() return c:GetName() end)
                local seg = (okn3 and type(cn) == "string" and cn)
                    or "?"
                scan(c, depth + 1,
                    (chain and (chain .. " > " .. seg) or seg))
            end
        end
    end
    -- scan protege : si une region inattendue fait planter le
    -- parcours, l'erreur s'AFFICHE (avant, elle partait dans
    -- BugSack et tuissait le reste de la sortie)
    local oks, errs = pcall(function()
        scan(root, 0, nil)
    end)
    if not oks then
        print("|cffff0000[erreur-scan]|r " .. tostring(errs))
    end
    print(string.format(
        "|cff00ff00[PersoUIForever]|r %d texture(s) anneau trouvee(s) dans UIParent", count))
end

-- /puihunt : demasque une frame qui apparait au survol (ex.
-- l'infobulle des buffs d'une target frame, impossible a fstack).
-- 1) /puihunt -> snapshot des frames VISIBLES a l'ecran
-- 2) survole le buff pour faire apparaitre l'infobulle
-- 3) /puihunt -> affiche les NOUVELLES frames visibles apparues
-- depuis, SANS AUCUNE HYPOTHESE DE NOM (c'est la V1 qui a permis
-- d'identifier AddonTooltip ; la recherche porte sur IsVisible)
SLASH_PERSOIHUNT1 = "/puihunt"
local huntSnapshot = nil
SlashCmdList.PERSOIHUNT = function()
    local shown = {}
    for k, v in pairs(_G) do
        if type(k) == "string" and type(v) == "table"
            and v.IsObjectType then
            local okS, isShown = pcall(v.IsShown, v)
            local okV, isVis = pcall(v.IsVisible, v)
            if okS and isShown and okV and isVis then
                shown[k] = true
            end
        end
    end
    -- dark-159 : sur ce client, les tooltips ne sont PAS dans _G
    -- (preuve /puidump) - on scanne AUSSI les enfants nommes
    -- d'UIParent (meme resolution que le moteur) pour que le hunt
    -- voie les frames comme la tooltip d'un lien de chat
    local okk, kids = pcall(function()
        return { UIParent:GetChildren() }
    end)
    if okk and kids then
        for _, c in ipairs(kids) do
            local okn, cn = pcall(function()
                return c:GetName()
            end)
            if okn and type(cn) == "string" and cn ~= "" then
                local okS, isShown = pcall(c.IsShown, c)
                local okV, isVis = pcall(c.IsVisible, c)
                if okS and isShown and okV and isVis then
                    shown[cn] = true
                end
            end
        end
    end
    if not huntSnapshot then
        huntSnapshot = shown
        print("|cff00ff00[PersoUIForever]|r Snapshot pris. Survole le buff pour afficher l'infobulle, puis retape /puihunt (sans quitter le survol).")
        return
    end
    local found = 0
    for k in pairs(shown) do
        if not huntSnapshot[k] then
            print("|cff00ff00[PersoUIForever]|r Nouvelle frame visible : " .. k)
            found = found + 1
            if found >= 30 then break end
        end
    end
    if found == 0 then
        print("|cffffd200[PersoUIForever]|r Aucune nouvelle frame visible.")
    end
    huntSnapshot = nil
end

-- /puiactive : pendant qu'une infobulle est affichee, liste les
-- frames "Tip" visibles avec leur couleur de bordure backdrop
-- (permet d'identifier laquelle reste doree)
SLASH_PERSOIACTIVE1 = "/puiactive"
SlashCmdList.PERSOIACTIVE = function()
    local found = 0
    for k, v in pairs(_G) do
        if type(k) == "string" and k:find("Tip", 1, true)
            and type(v) == "table" and v.IsObjectType then
            local okShown, isShown = pcall(v.IsShown, v)
            local okVis, isVis = pcall(v.IsVisible, v)
            if okShown and isShown and okVis and isVis then
                local r, g, b = -1, -1, -1
                pcall(function()
                    local rr, gg, bb = v:GetBackdropBorderColor()
                    r, g, b = rr or -1, gg or -1, bb or -1
                end)
                print(string.format(
                    "|cff00ff00[PersoUIForever]|r %s : visible, bordure RGB = %.2f %.2f %.2f",
                    k, r, g, b))
                found = found + 1
            end
        end
    end
    if found == 0 then
        print("|cffffd200[PersoUIForever]|r Aucune infobulle visible actuellement.")
    end
end

-- /puiborder : pendant qu'une infobulle est affichee, liste toutes
-- les frames qui occupent la meme zone d'ecran (avec leur strate
-- et leur frame level) - permet d'identifier une frame de bordure
-- dessinee PAR-DESSUS le tooltip par le client
SLASH_PERSOIBORDER1 = "/puiborder"
SlashCmdList.PERSOIBORDER = function()
    local tt = _G["GameTooltip"]
    if not tt or not tt:IsVisible() then
        print("|cffffd200[PersoUIForever]|r Survole le buff (infobulle affichee) puis retape /puiborder sans quitter le survol.")
        return
    end
    local okr, l, b, w, h = pcall(tt.GetRect, tt)
    if not okr or not l or not w or w <= 0 then
        print("|cffffd200[PersoUIForever]|r Impossible de localiser le tooltip.")
        return
    end
    local margin = 30
    local tl, tb, tr = l, b, l + w
    local tt2 = b + h
    local ttArea = w * h
    local found = 0
    for k, v in pairs(_G) do
        if type(k) == "string" and type(v) == "table" and v.IsObjectType then
            local okv, vis = pcall(v.IsVisible, v)
            if okv and vis then
                local ok, L, B, W, H = pcall(v.GetRect, v)
                if ok and L and W and W > 0 then
                    local intersects = not (L + W < tl - margin
                        or L > tr + margin
                        or B + H < tb - margin
                        or B > tt2 + margin)
                    if intersects then
                        local okl, lvl = pcall(v.GetFrameLevel, v)
                        local oks, strata = pcall(v.GetFrameStrata, v)
                        -- filtre selectif : uniquement les frames
                        -- prioritaires (strate TOOLTIP / DIALOG, ou
                        -- niveau eleve) - c'est la qu se cache une
                        -- eventuelle frame de bordure doree
                        if okl and type(lvl) == "number" and lvl > 100 then
                            print(string.format(
                                "|cff00ff00[PersoUIForever]|r %s | strate %s | niveau %d | %.0fx%.0f px",
                                k, tostring(strata), lvl, W, H))
                            found = found + 1
                        elseif okl and okv and (strata == "TOOLTIP"
                            or strata == "FULLSCREEN_DIALOG"
                            or strata == "DIALOG") then
                            print(string.format(
                                "|cff00ff00[PersoUIForever]|r %s | strate %s | niveau %s | %.0fx%.0f px",
                                k, tostring(strata), tostring(lvl), W, H))
                            found = found + 1
                        end
                    end
                end
            end
        end
    end
    if found == 0 then
        print("|cffffd200[PersoUIForever]|r Aucune frame trouvee dans la zone.")
    end
end

SLASH_PERSOIDARK1 = "/puidark"
SlashCmdList.PERSOIDARK = function()
    print("|cff00ff00[PersoUIForever]|r Build dark mode : dark-166")
    print("|cff00ff00[PersoUIForever]|r Dark mode : "
        .. (db.darkBorders and "active" or "desactive"))
    print("|cff00ff00[PersoUIForever]|r Barre honneur BG : "
        .. (honorBarHidden and "masquee (alpha 0)" or "visible"))
    local msc = _G["MainStatusTrackingBarContainer"]
    if msc then
        local okc, kids = pcall(function()
            return { msc:GetChildren() }
        end)
        local nk = (okc and kids) and #kids or -1
        print("|cff00ff00[PersoUIForever]|r Container barres : "
            .. nk .. " enfants, barre vivante : "
            .. (StatusContainerHasLiveBar(msc, 0) and "oui" or "non"))
    end
    print("|cff00ff00[PersoUIForever]|r Textures teintees au dernier passage : "
        .. darkTintCount)
    for _, entry in ipairs(DARK_FRAMES) do
        print("|cff00ff00[PersoUIForever]|r   - " .. entry.name .. " : "
            .. (_G[entry.name] and "present" or "absent"))
    end
    if darkLastError then
        print("|cffff0000[PersoUIForever]|r Erreur : " .. darkLastError)
    end
end

-- /puitrace <FrameName> : diagnostic pousse - dump les regions et
-- enfants d'une frame avec NOM, TAILLE et texture/atlas, pour
-- identifier precisement l'art de bordure et les icones quand le
-- filtrage automatique ne suffit pas. Resolution comme le dark mode :
-- _G d'abord, puis enfants directs d'UIParent
SLASH_PERSOUITRACE1 = "/puitrace"
SlashCmdList.PERSOUITRACE = function(msg)
    local name = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then
        print("|cff00ff00[PersoUIForever]|r Utilisation : /puitrace CompactRaidFrameManager")
        return
    end
    -- Resolution : la racine via _G puis les enfants d'UIParent
    -- (comme le dark mode), puis descente enfant par enfant pour
    -- les chemins pointes. Un enfant cree en code porte parfois
    -- seulement le dernier segment comme nom : on accepte soit le
    -- chemin complet accumule, soit le segment seul
    local parts = { strsplit(".", name) }
    local fr = _G[parts[1]]
    if not fr then
        local ok, kids = pcall(function()
            return { UIParent:GetChildren() }
        end)
        if ok and kids then
            for _, c in ipairs(kids) do
                local okn, cn = pcall(function()
                    return c:GetName()
                end)
                if okn and type(cn) == "string"
                    and cn == parts[1] then
                    fr = c
                    break
                end
            end
        end
    end
    if fr and #parts > 1 then
        -- les segments intermediaires ne sont pas toujours des
        -- enfants DIRECTS : le fstack affiche les niveaux a plat,
        -- la vraie hierarchie peut passer par des frames sans nom.
        -- On cherche donc chaque segment dans TOUT le sous-arbre
        -- (BFS limite en profondeur et en nombre de frames visitees)
        local accumulated = parts[1]
        for i = 2, #parts do
            accumulated = accumulated .. "." .. parts[i]
            local target = parts[i]
            local suffix = "." .. target
            local found = nil
            local queue = { { fr = fr, d = 0 } }
            local visited = 0
            while #queue > 0 and not found and visited < 400 do
                local node = table.remove(queue, 1)
                visited = visited + 1
                if node.d < 6 then
                    local ok, kids = pcall(function()
                        return { node.fr:GetChildren() }
                    end)
                    if ok and kids then
                        for _, c in ipairs(kids) do
                            local okn, cn = pcall(function()
                                return c:GetName()
                            end)
                            if okn and type(cn) == "string"
                                and (cn == accumulated
                                    or cn == target
                                    or cn:sub(-#suffix) == suffix) then
                                found = c
                                break
                            end
                            queue[#queue + 1] = { fr = c, d = node.d + 1 }
                        end
                    end
                end
            end
            if not found then
                print("|cffff0000[PersoUIForever]|r Sous-frame introuvable : "
                    .. target .. " (chemin : " .. accumulated .. ")")
                return
            end
            fr = found
        end
    end
    if not fr then
        print("|cffff0000[PersoUIForever]|r Frame introuvable : " .. name)
        return
    end
    local lines = 0
    local function dump(f, depth)
        if not f or depth > 6 or lines > 150 then return end
        local okn, fn = pcall(function() return f:GetName() end)
        fn = (okn and type(fn) == "string" and fn) or "(sans nom)"
        local okr, regions = pcall(function() return { f:GetRegions() } end)
        if okr and regions then
            for _, r in ipairs(regions) do
                if lines > 150 then return end
                local okt, cls = pcall(function() return r:GetObjectType() end)
                cls = (okt and cls) or "?"
                local okn2, rn = pcall(function() return r:GetName() end)
                rn = (okn2 and type(rn) == "string" and rn) or "(sans nom)"
                local info = ""
                if cls == "Texture" then
                    local okw, w, h = pcall(function()
                        return r:GetWidth(), r:GetHeight()
                    end)
                    if okw and w and h then
                        info = info .. string.format(" %.0fx%.0f", w, h)
                    end
                    local okv, vr, vg, vb = pcall(function()
                        return r:GetVertexColor()
                    end)
                    if okv and vr ~= nil then
                        if vr < 0.05 and vg < 0.05 and vb < 0.05 then
                            info = info .. " [teint]"
                        else
                            info = info .. string.format(
                                " [couleur %.2f,%.2f,%.2f]", vr, vg, vb)
                        end
                    end
                    local okp, path = pcall(function() return r:GetTexture() end)
                    if okp and type(path) == "string" then
                        info = info .. " " .. path:sub(-40)
                    elseif okp and type(path) == "number" then
                        info = info .. " fileID:" .. tostring(path)
                    else
                        local oka, at = pcall(function() return r:GetAtlas() end)
                        if oka and type(at) == "string" then
                            info = info .. " atlas:" .. at
                        end
                    end
                end
                print(string.format("|cffffff00[trace]|r %s%s (%s)%s",
                    string.rep("  ", depth), rn, cls, info))
                lines = lines + 1
            end
        end
        local okc, kids2 = pcall(function() return { f:GetChildren() } end)
        if okc and kids2 then
            for _, c in ipairs(kids2) do
                if lines > 150 then return end
                local okn3, cn = pcall(function() return c:GetName() end)
                cn = (okn3 and type(cn) == "string" and cn) or "(sans nom)"
                print(string.format("|cff00ffff[trace]|r %s> %s (frame)",
                    string.rep("  ", depth), cn))
                lines = lines + 1
                dump(c, depth + 1)
            end
        end
    end
    print("|cff00ff00[PersoUIForever]|r Trace de " .. name .. " :")
    dump(fr, 0)
    print("|cff00ff00[PersoUIForever]|r Fin (" .. lines .. " lignes)")
end

-- /puifixdark <FrameName> : experience - teinte TOUT le sous-arbre
-- (textures nommees et sans nom, toutes tailles) pour localiser une
-- bordure rebelle : si elle devient noire, elle vit dans ce
-- sous-arbre ; si elle reste doree, elle est ailleurs
SLASH_PERSOIFIXDARK1 = "/puifixdark"
SlashCmdList.PERSOIFIXDARK = function(msg)
    local name = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then
        print("|cff00ff00[PersoUIForever]|r Utilisation : /puifixdark CompactRaidFrameManager")
        return
    end
    local fr = _G[name]
    if not fr then
        local ok, kids = pcall(function() return { UIParent:GetChildren() } end)
        if ok and kids then
            for _, c in ipairs(kids) do
                local okn, cn = pcall(function() return c:GetName() end)
                if okn and type(cn) == "string" and cn == name then
                    fr = c
                    break
                end
            end
        end
    end
    if not fr then
        print("|cffff0000[PersoUIForever]|r Frame introuvable : " .. name)
        return
    end
    local entry = {
        allowBackground = true,
        unnamedDepth = 4,
        noShapeCheck = true,
        descendButtons = true,
        descendBars = true,
    }
    local ok, err = pcall(function()
        DarkenFrameDeep(fr, 0, 4, entry)
    end)
    if ok then
        print("|cff00ff00[PersoUIForever]|r Teinte forcee appliquee a " .. name)
    else
        print("|cffff0000[PersoUIForever]|r Erreur : " .. tostring(err))
    end
end

-- /puidump <FrameName> : diagnostic - affiche la structure d'une frame
-- (enfants et regions avec leurs noms et types) pour calibrer le dark mode
SLASH_PERSOUIDUMP1 = "/puidump"
SlashCmdList.PERSOUIDUMP = function(msg)
    if not msg or msg == "" then
        print("|cff00ff00[PersoUIForever]|r Utilisation : /puidump PlayerFrame ou /puidump find Frame")
        return
    end

    -- /puidump find <mot> : cherche les frames globales dont le nom
    -- contient <mot> (pour retrouver le vrai nom d'un cadre)
    if msg:find("^find%s+") then
        local word = msg:gsub("^find%s+", "")
        local found = 0
        for name in pairs(_G) do
            if type(name) == "string" and name:find(word, 1, true)
                and found < 30 then
                local v = _G[name]
                if type(v) == "table" and v.IsObjectType
                    and v:IsObjectType("Frame") then
                    print("|cff00ff00[PersoUIForever]|r Frame : " .. name)
                    found = found + 1
                end
            end
        end
        if found == 0 then
            print("|cffffd200[PersoUIForever]|r Aucune frame contenant : " .. word)
        end
        return
    end

    local fr = _G[msg]
    if not fr then
        print("|cffffd200[PersoUIForever]|r Frame inconnue : " .. msg)
        return
    end
    local function dump(f, depth)
        if depth > 3 then return end
        local ok, regions = pcall(function() return { f:GetRegions() } end)
        if ok and regions then
            for _, r in ipairs(regions) do
                if r.IsObjectType and r:IsObjectType("Texture") then
                    local okrn2, rn = pcall(r.GetName, r)
                    if not okrn2 or type(rn) ~= "string" then rn = "(sans nom)" end
                    -- couleur de teinte actuelle : l'or standard du
                    -- client est (1.00, 0.82, 0.00) - c'est ainsi qu'on
                    -- identifie la texture responsable d'une bordure
                    -- doree qui resiste
                    local vr, vg, vb = -1, -1, -1
                    pcall(function()
                        local rr, gg, bb = r:GetVertexColor()
                        vr, vg, vb = rr or -1, gg or -1, bb or -1
                    end)
                    local hidden = false
                    pcall(function()
                        if not r:IsVisible() then hidden = true end
                    end)
                    print(string.format("  %s Texture: %s | teinte %.2f %.2f %.2f%s",
                        string.rep("  ", depth), rn, vr, vg, vb,
                        hidden and " | MASQUEE" or ""))
                end
            end
        end
        local okc, children = pcall(function() return { f:GetChildren() } end)
        if okc and children then
            for _, c in ipairs(children) do
                local okcn3, cn = pcall(c.GetName, c)
                if not okcn3 or type(cn) ~= "string" then cn = "(sans nom)" end
                print(string.format("  %s Frame: %s", string.rep("  ", depth), cn))
                dump(c, depth + 1)
            end
        end
    end
    print("|cff00ff00[PersoUIForever]|r Structure de " .. msg .. " :")
    dump(fr, 1)
end

-- =============================
-- Boucle principale : 5 Hz (optimisation dark-83 : la charge de
-- base est encore divisee par 2 ; le survol des barres reagissent
-- en 200 ms, imperceptible a la souris). La boucle dark garde SA
-- cadence : compteur passe de 10 a 5 ticks = toujours 1 Hz
-- =============================
local TICK = 0.2
local elapsedAcc = 0
local darkTickCounter = 0
-- table de contexte reutilisee a chaque tick (voir OnUpdate)
local ctx = {}
local mainWatcher = CreateFrame("Frame")
mainWatcher:SetScript("OnUpdate", function(self, elapsed)
    elapsedAcc = elapsedAcc + elapsed
    if elapsedAcc < TICK then return end
    elapsedAcc = 0

    -- Trouve la barre 1 des qu'elle existe (message unique)
    if not bar then
        local b = FindBar()
        if b then
            bar = b
            DetachLeaveButton()
            print("|cff00ff00[" .. ADDON .. "]|r Barre d'action 1 geree comme les barres annexes.")
        end
    end

    if not db then return end

    -- FPS : applique visibilite + position (au chargement, sans Ctrl+R)
    ApplyFpsVisibility()

    -- Bouton Social : REPOSITIONNE a chaque passage (comme avant
    -- l'optimisation) pour contrer les repositionnements du client
    -- (furtif, combat) ; a 5 passages/s le cout est negligeable.
    ApplySocialPosition()
    -- Cible de cible : REPOSITIONNEE a chaque passage pour
    -- contrer les repositionnements du client, comme le bouton Social
    ApplyTotPosition()
    -- Barre d'honneur BG : masquee en champ de bataille (alpha 0,
    -- sans relancer la mise en page du client)
    UpdateHonorBarHide()
    -- Widget d'avancement du BG : decale sous les barres de statut
    ApplyBgWidgetPosition()
    -- Barre de reputation en BG : montee a l'emplacement libre de la
    -- barre principale (honneur masque)
    ApplyBgRepBarPosition()

    -- Bouton "Quitter le vehicule" : relance la recuperation tant
    -- qu'elle n'a pas reussi (le bouton peut naitre plus tard),
    -- puis gere sa visibilite (visible seulement en trajet/vehicule)
    DetachLeaveButton()

    -- Tests partages : calcules UNE fois, utilises par toutes les barres.
    -- Pas de cache de position souris (GetMousePosition peu fiable sur
    -- ce client) : le survol est reevalue a chaque passage, comme avant.
    -- OPTIMISATION : ctx reutilise (une seule table allouee au
    -- chargement) au lieu d'une nouvelle table a chaque tick
    local spells = _G["PlayerSpellsFrame"]
    local profs = _G["ProfessionsFrame"]
    ctx.pickup = CursorHoldsSomething()
    ctx.spells = spells and spells:IsShown() or false
    ctx.profs = profs and profs:IsShown() or false
    ctx.vehicle = InVehicleOrPossessed()
    UpdateLeaveButton()
    UpdateSideBars(ctx)
    UpdateDarkBorders()
    -- Fenetres de menu : teinte intensive (5 Hz) pendant les
    -- 0,6 s suivant leur ouverture - le contenu cree paresseusement
    -- par le client est rattrape immediatement, plus de delai a la
    -- premiere ouverture
    UpdateMenuFreshness()
    -- OPTIMISATION : le dark mode tourne a 1 passage/s (au lieu de
    -- 5) ; les hooks re-noircissent deja instantanement tout ce que
    -- le client recolore, la boucle ne sert qu'aux rattrapages
    darkTickCounter = darkTickCounter + 1
    if darkTickCounter >= 5 then
        darkTickCounter = 0
        UpdateDarkFrames()
    end

    -- Fix furtif : tente l'installation tant qu'elle n'a pas reussi
    -- (barre/boutons pas encore crees, ou combat en cours) ;
    -- desinstalle proprement si l'option a ete decochee
    if db then
        if stealthIsRogue and db.stealthBar then
            InstallStealthBar()
        elseif stealthInstalled then
            UninstallStealthBar()
        end
    end
end)

-- =============================
-- Interface d'options en jeu
-- =============================
local function BuildOptions()
    local panel = CreateFrame("Frame", ADDON .. "OptionsPanel")
    panel.name = ADDON

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(ADDON)

    -- Fenetre a taille fixe avec defilement vertical
    local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -48)
    scroll:SetPoint("BOTTOMRIGHT", -12, 12)

    local content = CreateFrame("Frame", nil, scroll)
    content:SetWidth(620)
    scroll:SetScrollChild(content)

    -- Titre de section (paragraphe) : toujours aligne a gauche
    -- sur le bord du contenu, sans decalage herite des widgets
    local function MakeSection(anchor, text)
        local h = content:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        h:SetPoint("TOP", anchor, "BOTTOM", 0, -28)
        h:SetPoint("LEFT", content, "LEFT", 0, 0)
        h:SetText(text)
        local line = content:CreateTexture(nil, "OVERLAY")
        line:SetColorTexture(0.4, 0.4, 0.4, 0.5)
        line:SetHeight(1)
        line:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -4)
        line:SetPoint("RIGHT", content, "RIGHT", 0, 0)
        return h
    end

    -- Fabrique une case a cocher (template selon disponibilite du client)
    local function MakeCheckbox(anchor, text, tooltip, get, set)
        local cb
        local ok = pcall(function()
            cb = CreateFrame("CheckButton", nil, content, "UICheckButtonTemplate")
        end)
        if not ok or not cb then
            cb = CreateFrame("CheckButton", nil, content, "SettingsCheckBoxTemplate")
        end
        cb:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -12)
        local label = cb:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetPoint("LEFT", cb, "RIGHT", 6, 1)
        label:SetText(text)
        cb.tooltipText = tooltip
        cb:SetChecked(get())
        cb:SetScript("OnClick", function(self)
            set(self:GetChecked())
            self:SetChecked(get())
        end)
        return cb
    end

    -- Fabrique un curseur de valeur (step optionnel, par defaut 1 ;
    -- un step < 1 autorise les valeurs decimales, ex. 0.1)
    local function MakeSlider(anchor, text, minV, maxV, get, set, step)
        step = step or 1
        local s
        local ok = pcall(function()
            s = CreateFrame("Slider", nil, content, "OptionsSliderTemplate")
        end)
        if not ok or not s then
            s = CreateFrame("Slider", nil, content)
        end
        s:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 10, -24)
        s:SetMinMaxValues(minV, maxV)
        s:SetValueStep(step)
        s:SetObeyStepOnDrag(true)
        s:SetWidth(220)

        local label = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetPoint("BOTTOMLEFT", s, "TOPLEFT", 0, 2)
        label:SetText(text)

        local val = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        val:SetPoint("LEFT", s, "RIGHT", 10, 0)
        local function fmt(v)
            if step < 1 then
                return string.format("%.1f", v)
            end
            return tostring(math.floor(v + 0.5))
        end
        val:SetText(fmt(get()))

        s:SetValue(get())
        s:SetScript("OnValueChanged", function(self, v)
            v = math.floor(v / step + 0.5) * step
            set(v)
            val:SetText(fmt(get()))
        end)
        return s
    end

    -- Point de depart du contenu defilant
    local top = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    top:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -4)
    top:SetText("Configuration de l'interface - v1")

    -- ==========================================
    -- Section 1 : Barres d'action (visibles au survol)
    -- ==========================================
    local sec1 = MakeSection(top, "Barres d'actions")
    local cbBar = MakeCheckbox(
        sec1,
        "Masquer la barre d'action 1 (visible en vÃ©hicule de quete)",
        "Masque la barre 1 par defaut. Elle s'affiche au survol de la souris, au glisser-deposer d'un skill/macro, a l'ouverture du grimoire ou des metiers, et automatiquement en vehicule de quete.",
        function() return db.hideBar1 end,
        function(v) db.hideBar1 = v end
    )

    -- Barres annexes (dans la meme section "Barres d'actions")
    local cbLeft = MakeCheckbox(
        cbBar,
        "Masquer MultiBarLeft (visible au survol de la souris)",
        "Masque la barre annexe gauche par defaut. Elle s'affiche quand la souris la survole ou quand le curseur porte un skill/macro.",
        function() return db.hideLeft end,
        function(v) db.hideLeft = v end
    )
    local cbRight = MakeCheckbox(
        cbLeft,
        "Masquer MultiBarRight (visible au survol de la souris)",
        "Masque la barre annexe droite par defaut. Elle s'affiche quand la souris la survole ou quand le curseur porte un skill/macro.",
        function() return db.hideRight end,
        function(v) db.hideRight = v end
    )
    local cbBottomLeft = MakeCheckbox(
        cbRight,
        "Masquer MultiBarBottomLeft (visible au survol de la souris)",
        "Masque la barre en bas a gauche par defaut. Elle s'affiche au survol, au glisser-deposer, ou avec le grimoire/les metiers.",
        function() return db.hideBottomLeft end,
        function(v) db.hideBottomLeft = v end
    )
    local cbBottomRight = MakeCheckbox(
        cbBottomLeft,
        "Masquer MultiBarBottomRight (visible au survol de la souris)",
        "Masque la barre en bas a droite par defaut. Elle s'affiche au survol, au glisser-deposer, ou avec le grimoire/les metiers.",
        function() return db.hideBottomRight end,
        function(v) db.hideBottomRight = v end
    )
    local cbBar5 = MakeCheckbox(
        cbBottomRight,
        "Masquer MultiBar5 (visible au survol de la souris)",
        "Masque la barre 5 par defaut. Elle s'affiche au survol, au glisser-deposer, ou avec le grimoire/les metiers.",
        function() return db.hideBar5 end,
        function(v) db.hideBar5 = v end
    )
    local cbBar6 = MakeCheckbox(
        cbBar5,
        "Masquer MultiBar6 (visible au survol de la souris)",
        "Masque la barre 6 par defaut. Elle s'affiche au survol, au glisser-deposer, ou avec le grimoire/les metiers.",
        function() return db.hideBar6 end,
        function(v) db.hideBar6 = v end
    )
    local cbBar7 = MakeCheckbox(
        cbBar6,
        "Masquer MultiBar7 (visible au survol de la souris)",
        "Masque la barre 7 par defaut. Elle s'affiche au survol, au glisser-deposer, ou avec le grimoire/les metiers.",
        function() return db.hideBar7 end,
        function(v) db.hideBar7 = v end
    )
    local cbDark = MakeCheckbox(
        cbBar7,
        "Dark mode : bordures des boutons en noir",
        "Met en noir les bordures des boutons de toutes les barres d'action. Desactive : bordures d'origine du client.",
        function() return db.darkBorders end,
        function(v) db.darkBorders = v end
    )

    -- ==========================================
    -- Section 2 : Compteur de FPS
    -- ==========================================
    local sec2 = MakeSection(cbDark, "Compteur de FPS")
    local cbFps = MakeCheckbox(
        sec2,
        "Afficher le compteur de FPS sous la minimap",
        "Affiche le compteur de FPS en dessous de la minimap, au chargement du jeu, sans Ctrl+R.",
        function() return db.showFps end,
        function(v)
            db.showFps = v
            ApplyFpsVisibility()
        end
    )
    local sliderX = MakeSlider(
        cbFps,
        "Position X du compteur de FPS", -200, 200,
        function() return db.fpsX end,
        function(v)
            db.fpsX = v
            fpsPositioned = false
            ApplyFpsVisibility()
        end
    )
    local sliderY = MakeSlider(
        sliderX,
        "Position Y du compteur de FPS", -300, 50,
        function() return db.fpsY end,
        function(v)
            db.fpsY = v
            fpsPositioned = false
            ApplyFpsVisibility()
        end
    )

    -- ==========================================
    -- Section 2b : Barres de statut
    -- ==========================================
    local sec2b = MakeSection(sliderY, "Barres de statut")
    local cbHonorBg = MakeCheckbox(
        sec2b,
        "Masquer la barre d'honneur en champ de bataille",
        "Le client affiche par erreur une barre d'honneur (0/5500, style retail) en BG. Cette option la masque. La frame reste affichee pour le client : la barre de reputation secondaire ne bouge pas et ne prend pas la place de la barre principale.",
        function() return db.hideHonorBg end,
        function(v) db.hideHonorBg = v end
    )
    local cbBgWidget = MakeCheckbox(
        cbHonorBg,
        "Decaler le widget d'avancement du BG sous les barres",
        "En BG, le widget de progression (score) s'affiche a une position fixe qui ne tient pas compte des barres de statut et les recouvre. Cette option l'aligne automatiquement juste sous la ligne de buffs, au niveau des barres ; hors BG, il revient a sa position d'origine.",
        function() return db.moveBgWidget end,
        function(v)
            db.moveBgWidget = v
            ApplyBgWidgetPosition()
        end
    )
    local cbBgRepUp = MakeCheckbox(
        cbBgWidget,
        "Monter la barre de reputation a la place de la barre principale en BG",
        "En BG, la barre d'honneur etant masquee, l'emplacement de la barre principale est libre : la barre de reputation y monte et ne descend plus dans la zone du widget de progression. Necessite l'option de masquage de la barre d'honneur. Hors BG, la barre revient a sa position d'origine.",
        function() return db.bgRepUp end,
        function(v)
            db.bgRepUp = v
            ApplyBgRepBarPosition()
        end
    )

    -- ==========================================
    -- Section 3 : Bouton Social
    -- ==========================================
    local sec3 = MakeSection(cbBgRepUp, "Bouton Social")
    local cbSocial = MakeCheckbox(
        sec3,
        "Deplacer le bouton Social (QuickJoinToastButton)",
        "Active le deplacement du bouton Social au-dessus de la fenetre de chat. Desactive, il garde sa position d'origine.",
        function() return db.moveSocial end,
        function(v) db.moveSocial = v end
    )
    local sliderSocialX = MakeSlider(
        cbSocial,
        "Position X du bouton Social", -400, 400,
        function() return db.socialX end,
        function(v) db.socialX = v end
    )
    local sliderSocialY = MakeSlider(
        sliderSocialX,
        "Position Y du bouton Social", -400, 400,
        function() return db.socialY end,
        function(v) db.socialY = v end
    )

    -- ==========================================
    -- Section 3b : Cible de cible (ToT)
    -- ==========================================
    local sec3b = MakeSection(sliderSocialY, "Cible de cible (ToT)")
    local cbTot = MakeCheckbox(
        sec3b,
        "Deplacer la cible de cible (TargetFrameToT)",
        "Active le deplacement de la cible de cible (le cadre sous la cible, non modifiable en jeu). Sa position d'origine est conservee et les decalages X/Y s'y ajoutent. Desactive, la frame revient a sa position d'origine.",
        function() return db.moveTot end,
        function(v)
            db.moveTot = v
            ApplyTotPosition()
        end
    )
    local sliderTotX = MakeSlider(
        cbTot,
        "Position X de la cible de cible", -400, 400,
        function() return db.totX end,
        function(v)
            db.totX = v
            ApplyTotPosition()
        end
    )
    local sliderTotY = MakeSlider(
        sliderTotX,
        "Position Y de la cible de cible", -400, 400,
        function() return db.totY end,
        function(v)
            db.totY = v
            ApplyTotPosition()
        end
    )

    -- ==========================================
    -- Section 4 : Nameplates - icones CC
    -- ==========================================
    local sec4 = MakeSection(sliderTotY, "Nameplates - icones de controle de foule (CC)")
    local cbCC = MakeCheckbox(
        sec4,
        "Activer le fix des icones CC sur les nameplates",
        "Place les icones de controle de foule (CC) a droite du badge de niveau des nameplates et les agrandit. Desactive : position et taille d'origine du client.",
        function() return db.ccFix end,
        function(v)
            db.ccFix = v
            ApplyCCToAllPlates()
        end
    )
    local sliderCCScale = MakeSlider(
        cbCC,
        "Echelle des icones CC", 1.0, 4.0,
        function() return db.ccScale end,
        function(v)
            db.ccScale = v
            ApplyCCToAllPlates()
        end,
        0.1
    )
    local sliderCCGap = MakeSlider(
        sliderCCScale,
        "Ecart avec le badge de niveau", 0, 20,
        function() return db.ccGap end,
        function(v)
            db.ccGap = v
            ApplyCCToAllPlates()
        end
    )

    -- dark-164 : fix du bug client (CC invisibles en monde ouvert)
    local cbCCWorld = MakeCheckbox(
        sliderCCGap,
        "Afficher les CC des joueurs ennemis en monde ouvert",
        "Contourne un bug du client : les icones de controle de foule ne s'affichent pas sur les nameplates des joueurs ennemis hors BG/arene (monde ouvert, duels). Le fix force leur affichage ; en BG le client les affiche deja.",
        function() return db.ccWorldPvP end,
        function(v)
            db.ccWorldPvP = v
            ApplyCCToAllPlates()
        end
    )

    -- ==========================================
    -- Section 5 : Barre furtif (voleur)
    -- ==========================================
    -- dark-166 : la section 5 doit s'ancrer sur la DERNIERE case
    -- de la section 4 (cbCCWorld, ajoutee dark-164), pas sur le
    -- slider - sinon le titre "Barre furtif" chevauche la case
    -- (retour utilisateur : espacement manquant)
    local sec5 = MakeSection(cbCCWorld, "Barre furtif (voleur)")
    local cbStealth = MakeCheckbox(
        sec5,
        "Corriger le changement de barre en furtif",
        "Force la page de la barre d'action 1 sur la barre bonus furtif quand le voleur passe camoufle (fonctionne en combat). Desactive : comportement natif du client. Sans effet sur les autres classes.",
        function() return db.stealthBar end,
        function(v) db.stealthBar = v end
    )

    -- Hauteur du contenu defilant : jusqu'au dernier widget + marge
    content:SetHeight(1150)

    -- Enregistrement dans les options d'addons (API selon le client)
    local ok1 = pcall(InterfaceOptions_AddCategory, panel)
    if ok1 then
        print("|cff00ff00[" .. ADDON .. "]|r Panneau d'options enregistre (InterfaceOptions).")
        return
    end
    -- API moderne (Dragonflight et +) : canvas layout + categorie addon
    local ok2 = pcall(function()
        local category = Settings.RegisterCanvasLayoutCategory(panel, ADDON, ADDON)
        category.ID = ADDON
        Settings.RegisterAddOnCategory(category)
    end)
    if ok2 then
        print("|cff00ff00[" .. ADDON .. "]|r Panneau d'options enregistre (Settings).")
        return
    end
    print("|cffff0000[" .. ADDON .. "]|r Echec de l'enregistrement du panneau d'options.")
end

-- =============================
-- Initialisation
-- =============================
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        PersoUIForeverDB = PersoUIForeverDB or {}
        db = PersoUIForeverDB
        for k, v in pairs(defaults) do
            if db[k] == nil then db[k] = v end
        end
        -- Le fix furtif ne concerne que les voleurs (verifie une seule fois)
        local _, class = UnitClass("player")
        stealthIsRogue = (class == "ROGUE")
        BuildOptions()
        print("|cff00ff00[" .. ADDON .. "]|r v1 charge.")
    end
end)
