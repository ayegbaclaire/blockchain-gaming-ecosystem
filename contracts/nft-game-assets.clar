;; NFT Game Assets Contract
;; NFT contract for creating and managing unique game assets including characters, 
;; weapons, items, and achievements that can be used across different games in the ecosystem.

;; Token Definition - SIP-009 compliant NFT
(define-non-fungible-token game-asset uint)

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u400))
(define-constant ERR-NOT-FOUND (err u401))
(define-constant ERR-ALREADY-EXISTS (err u402))
(define-constant ERR-INVALID-ASSET (err u403))
(define-constant ERR-TRANSFER-FAILED (err u404))
(define-constant ERR-INSUFFICIENT-BALANCE (err u405))
(define-constant ERR-ASSET-LOCKED (err u406))
(define-constant ERR-INVALID-METADATA (err u407))

;; Asset Types
(define-constant ASSET-TYPE-CHARACTER "character")
(define-constant ASSET-TYPE-WEAPON "weapon")
(define-constant ASSET-TYPE-ITEM "item")
(define-constant ASSET-TYPE-ACHIEVEMENT "achievement")
(define-constant ASSET-TYPE-LAND "land")

;; Rarity Levels
(define-constant RARITY-COMMON u1)
(define-constant RARITY-UNCOMMON u2)
(define-constant RARITY-RARE u3)
(define-constant RARITY-EPIC u4)
(define-constant RARITY-LEGENDARY u5)

;; Data Variables
(define-data-var next-asset-id uint u1)
(define-data-var contract-paused bool false)
(define-data-var mint-fee uint u1000000) ;; 1 STX
(define-data-var royalty-rate uint u500) ;; 5%

;; Data Maps
(define-map assets uint {
    asset-type: (string-ascii 20),
    name: (string-ascii 50),
    description: (string-utf8 200),
    image-uri: (optional (string-utf8 200)),
    rarity: uint,
    attributes: (string-utf8 500),
    creator: principal,
    created-at: uint,
    transferable: bool,
    game-specific: (optional (string-ascii 30))
})

(define-map asset-stats uint {
    level: uint,
    experience: uint,
    strength: uint,
    agility: uint,
    magic: uint,
    durability: uint,
    max-durability: uint
})

(define-map asset-usage uint {
    times-used: uint,
    last-used: uint,
    games-used: (list 10 (string-ascii 30))
})

(define-map authorized-games principal bool)
(define-map authorized-minters principal bool)
(define-map asset-locks uint {
    locked: bool,
    locked-until: uint,
    reason: (string-ascii 50)
})

(define-map collections (string-ascii 30) {
    name: (string-ascii 50),
    creator: principal,
    total-supply: uint,
    max-supply: uint
})

(define-map achievement-requirements uint {
    game: (string-ascii 30),
    requirement-type: (string-ascii 20),
    requirement-value: uint,
    verified: bool
})

;; Private Functions

(define-private (is-authorized-game (game principal))
    (default-to false (map-get? authorized-games game))
)

(define-private (is-authorized-minter (minter principal))
    (or (is-eq minter CONTRACT-OWNER) (default-to false (map-get? authorized-minters minter)))
)

(define-private (is-asset-transferable (asset-id uint))
    (match (map-get? assets asset-id)
        asset-data (get transferable asset-data)
        false
    )
)

(define-private (is-asset-locked (asset-id uint))
    (match (map-get? asset-locks asset-id)
        lock-data 
            (and 
                (get locked lock-data)
                (> (get locked-until lock-data) block-height)
            )
        false
    )
)

(define-private (generate-asset-id)
    (let (
        (current-id (var-get next-asset-id))
    )
        (var-set next-asset-id (+ current-id u1))
        current-id
    )
)

(define-private (validate-asset-type (asset-type (string-ascii 20)))
    (or 
        (is-eq asset-type ASSET-TYPE-CHARACTER)
        (or (is-eq asset-type ASSET-TYPE-WEAPON)
            (or (is-eq asset-type ASSET-TYPE-ITEM)
                (or (is-eq asset-type ASSET-TYPE-ACHIEVEMENT)
                    (is-eq asset-type ASSET-TYPE-LAND)
                )
            )
        )
    )
)

(define-private (validate-rarity (rarity uint))
    (and (>= rarity RARITY-COMMON) (<= rarity RARITY-LEGENDARY))
)

(define-private (calculate-mint-cost (rarity uint))
    (let (
        (base-fee (var-get mint-fee))
    )
        (* base-fee rarity)
    )
)

;; Read-Only Functions

(define-read-only (get-last-token-id)
    (ok (- (var-get next-asset-id) u1))
)

(define-read-only (get-token-uri (asset-id uint))
    (match (map-get? assets asset-id)
        asset-data (ok (get image-uri asset-data))
        ERR-NOT-FOUND
    )
)

(define-read-only (get-owner (asset-id uint))
    (ok (nft-get-owner? game-asset asset-id))
)

(define-read-only (get-asset-info (asset-id uint))
    (map-get? assets asset-id)
)

(define-read-only (get-asset-stats (asset-id uint))
    (map-get? asset-stats asset-id)
)

(define-read-only (get-asset-usage (asset-id uint))
    (map-get? asset-usage asset-id)
)

(define-read-only (owns-asset (owner principal) (asset-id uint))
    (is-eq (nft-get-owner? game-asset asset-id) (some owner))
)

(define-read-only (get-assets-by-owner (owner principal) (limit uint))
    ;; This would require indexing in a real implementation
    ;; For now, returns empty list as placeholder
    (ok (list))
)

(define-read-only (get-collection-info (collection-name (string-ascii 30)))
    (map-get? collections collection-name)
)

(define-read-only (is-contract-paused)
    (var-get contract-paused)
)

(define-read-only (get-mint-fee)
    (var-get mint-fee)
)

(define-read-only (get-royalty-rate)
    (var-get royalty-rate)
)

;; Public Functions

(define-public (mint-asset 
    (recipient principal) 
    (asset-type (string-ascii 20))
    (name (string-ascii 50))
    (description (string-utf8 200))
    (rarity uint)
    (attributes (string-utf8 500))
    (image-uri (optional (string-utf8 200)))
    (game-specific (optional (string-ascii 30)))
)
    (begin
        (asserts! (not (var-get contract-paused)) ERR-UNAUTHORIZED)
        (asserts! (is-authorized-minter tx-sender) ERR-UNAUTHORIZED)
        (asserts! (validate-asset-type asset-type) ERR-INVALID-ASSET)
        (asserts! (validate-rarity rarity) ERR-INVALID-ASSET)
        
        (let (
            (asset-id (generate-asset-id))
            (mint-cost (calculate-mint-cost rarity))
        )
            ;; Charge minting fee (if not contract owner)
            (if (not (is-eq tx-sender CONTRACT-OWNER))
                (try! (stx-transfer? mint-cost tx-sender CONTRACT-OWNER))
                true
            )
            
            ;; Mint the NFT
            (try! (nft-mint? game-asset asset-id recipient))
            
            ;; Store asset metadata
            (map-set assets asset-id {
                asset-type: asset-type,
                name: name,
                description: description,
                image-uri: image-uri,
                rarity: rarity,
                attributes: attributes,
                creator: tx-sender,
                created-at: block-height,
                transferable: true,
                game-specific: game-specific
            })
            
            ;; Initialize stats for characters and weapons
            (if (or (is-eq asset-type ASSET-TYPE-CHARACTER) (is-eq asset-type ASSET-TYPE-WEAPON))
                (map-set asset-stats asset-id {
                    level: u1,
                    experience: u0,
                    strength: (* rarity u10),
                    agility: (* rarity u8),
                    magic: (* rarity u6),
                    durability: (* rarity u50),
                    max-durability: (* rarity u50)
                })
                true
            )
            
            ;; Initialize usage tracking
            (map-set asset-usage asset-id {
                times-used: u0,
                last-used: u0,
                games-used: (list)
            })
            
            (ok asset-id)
        )
    )
)

(define-public (transfer (asset-id uint) (sender principal) (recipient principal))
    (begin
        (asserts! (not (var-get contract-paused)) ERR-UNAUTHORIZED)
        (asserts! (is-eq tx-sender sender) ERR-UNAUTHORIZED)
        (asserts! (is-asset-transferable asset-id) ERR-TRANSFER-FAILED)
        (asserts! (not (is-asset-locked asset-id)) ERR-ASSET-LOCKED)
        
        (try! (nft-transfer? game-asset asset-id sender recipient))
        (ok true)
    )
)

(define-public (update-asset-stats 
    (asset-id uint) 
    (level uint) 
    (experience uint)
    (strength uint)
    (agility uint)
    (magic uint)
    (durability uint)
)
    (begin
        (asserts! (is-authorized-game tx-sender) ERR-UNAUTHORIZED)
        (asserts! (is-some (nft-get-owner? game-asset asset-id)) ERR-NOT-FOUND)
        
        (let (
            (current-stats (unwrap! (map-get? asset-stats asset-id) ERR-NOT-FOUND))
            (max-durability (get max-durability current-stats))
        )
            (map-set asset-stats asset-id {
                level: level,
                experience: experience,
                strength: strength,
                agility: agility,
                magic: magic,
                durability: (min durability max-durability),
                max-durability: max-durability
            })
            
            (ok true)
        )
    )
)

(define-public (use-asset (asset-id uint) (game-name (string-ascii 30)))
    (begin
        (asserts! (is-authorized-game tx-sender) ERR-UNAUTHORIZED)
        
        (let (
            (owner (unwrap! (nft-get-owner? game-asset asset-id) ERR-NOT-FOUND))
            (current-usage (unwrap! (map-get? asset-usage asset-id) ERR-NOT-FOUND))
            (current-games (get games-used current-usage))
        )
            ;; Update usage statistics
            (map-set asset-usage asset-id {
                times-used: (+ (get times-used current-usage) u1),
                last-used: block-height,
                games-used: (unwrap! (as-max-len? (append current-games game-name) u10) current-games)
            })
            
            (ok true)
        )
    )
)

(define-public (burn-asset (asset-id uint))
    (begin
        (let (
            (owner (unwrap! (nft-get-owner? game-asset asset-id) ERR-NOT-FOUND))
        )
            (asserts! (is-eq tx-sender owner) ERR-UNAUTHORIZED)
            (asserts! (not (is-asset-locked asset-id)) ERR-ASSET-LOCKED)
            
            ;; Burn the NFT
            (try! (nft-burn? game-asset asset-id owner))
            
            ;; Clean up maps
            (map-delete assets asset-id)
            (map-delete asset-stats asset-id)
            (map-delete asset-usage asset-id)
            (map-delete asset-locks asset-id)
            
            (ok true)
        )
    )
)

(define-public (lock-asset (asset-id uint) (lock-duration uint) (reason (string-ascii 50)))
    (begin
        (asserts! (is-authorized-game tx-sender) ERR-UNAUTHORIZED)
        (asserts! (is-some (nft-get-owner? game-asset asset-id)) ERR-NOT-FOUND)
        
        (map-set asset-locks asset-id {
            locked: true,
            locked-until: (+ block-height lock-duration),
            reason: reason
        })
        
        (ok true)
    )
)

(define-public (unlock-asset (asset-id uint))
    (begin
        (asserts! (is-authorized-game tx-sender) ERR-UNAUTHORIZED)
        (asserts! (is-some (nft-get-owner? game-asset asset-id)) ERR-NOT-FOUND)
        
        (map-delete asset-locks asset-id)
        (ok true)
    )
)

(define-public (create-collection 
    (collection-name (string-ascii 30))
    (display-name (string-ascii 50))
    (max-supply uint)
)
    (begin
        (asserts! (is-authorized-minter tx-sender) ERR-UNAUTHORIZED)
        (asserts! (is-none (map-get? collections collection-name)) ERR-ALREADY-EXISTS)
        
        (map-set collections collection-name {
            name: display-name,
            creator: tx-sender,
            total-supply: u0,
            max-supply: max-supply
        })
        
        (ok collection-name)
    )
)

(define-public (mint-achievement 
    (recipient principal)
    (name (string-ascii 50))
    (description (string-utf8 200))
    (game (string-ascii 30))
    (requirement-type (string-ascii 20))
    (requirement-value uint)
)
    (begin
        (asserts! (is-authorized-game tx-sender) ERR-UNAUTHORIZED)
        
        (let (
            (asset-id (generate-asset-id))
        )
            ;; Mint achievement NFT
            (try! (nft-mint? game-asset asset-id recipient))
            
            ;; Store achievement metadata
            (map-set assets asset-id {
                asset-type: ASSET-TYPE-ACHIEVEMENT,
                name: name,
                description: description,
                image-uri: none,
                rarity: RARITY-RARE,
                attributes: (concat "Game: " game),
                creator: tx-sender,
                created-at: block-height,
                transferable: false,
                game-specific: (some game)
            })
            
            ;; Store achievement requirements
            (map-set achievement-requirements asset-id {
                game: game,
                requirement-type: requirement-type,
                requirement-value: requirement-value,
                verified: true
            })
            
            (ok asset-id)
        )
    )
)

;; Admin Functions

(define-public (authorize-game (game principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (map-set authorized-games game true)
        (ok true)
    )
)

(define-public (revoke-game (game principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (map-set authorized-games game false)
        (ok true)
    )
)

(define-public (authorize-minter (minter principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (map-set authorized-minters minter true)
        (ok true)
    )
)

(define-public (revoke-minter (minter principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (map-set authorized-minters minter false)
        (ok true)
    )
)

(define-public (set-mint-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (var-set mint-fee new-fee)
        (ok new-fee)
    )
)

(define-public (set-royalty-rate (new-rate uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (asserts! (<= new-rate u1000) ERR-INVALID-ASSET) ;; Max 10%
        (var-set royalty-rate new-rate)
        (ok new-rate)
    )
)

(define-public (pause-contract)
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (var-set contract-paused true)
        (ok true)
    )
)

(define-public (unpause-contract)
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (var-set contract-paused false)
        (ok true)
    )
)
