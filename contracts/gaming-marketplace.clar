;; Gaming Marketplace Contract
;; Decentralized marketplace contract where players can buy, sell, and auction their 
;; gaming assets with automated royalty distribution to game developers.

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u500))
(define-constant ERR-NOT-FOUND (err u501))
(define-constant ERR-ALREADY-EXISTS (err u502))
(define-constant ERR-INVALID-PRICE (err u503))
(define-constant ERR-INSUFFICIENT-FUNDS (err u504))
(define-constant ERR-AUCTION-ENDED (err u505))
(define-constant ERR-AUCTION-ACTIVE (err u506))
(define-constant ERR-INVALID-BID (err u507))
(define-constant ERR-ASSET-NOT-OWNED (err u508))
(define-constant ERR-MARKETPLACE-PAUSED (err u509))
(define-constant ERR-INVALID-DURATION (err u510))

;; Marketplace Settings
(define-constant MARKETPLACE-FEE u250) ;; 2.5%
(define-constant MIN-AUCTION-DURATION u144) ;; ~24 hours
(define-constant MAX-AUCTION-DURATION u1008) ;; ~7 days
(define-constant MIN-PRICE u1000000) ;; 1 STX
(define-constant BID-INCREMENT-RATE u500) ;; 5% minimum bid increment

;; Data Variables
(define-data-var next-listing-id uint u1)
(define-data-var next-auction-id uint u1)
(define-data-var marketplace-paused bool false)
(define-data-var marketplace-fee uint MARKETPLACE-FEE)
(define-data-var platform-treasury principal tx-sender)

;; Data Maps
(define-map listings uint {
    seller: principal,
    asset-contract: principal,
    asset-id: uint,
    price: uint,
    created-at: uint,
    expires-at: uint,
    active: bool
})

(define-map auctions uint {
    seller: principal,
    asset-contract: principal,
    asset-id: uint,
    starting-price: uint,
    current-bid: uint,
    highest-bidder: (optional principal),
    started-at: uint,
    ends-at: uint,
    ended: bool,
    reserve-met: bool
})

(define-map bids {
    auction-id: uint,
    bidder: principal
} {
    amount: uint,
    timestamp: uint
})

(define-map developers principal {
    name: (string-ascii 50),
    royalty-rate: uint, ;; basis points (e.g., 500 = 5%)
    earnings: uint,
    assets-created: uint,
    active: bool
})

(define-map asset-royalties {
    asset-contract: principal,
    asset-id: uint
} {
    creator: principal,
    royalty-rate: uint
})

(define-map sales-history uint {
    asset-contract: principal,
    asset-id: uint,
    seller: principal,
    buyer: principal,
    price: uint,
    sale-type: (string-ascii 10), ;; "listing" or "auction"
    timestamp: uint
})

(define-map price-history {
    asset-contract: principal,
    asset-id: uint
} {
    prices: (list 10 uint),
    timestamps: (list 10 uint),
    average-price: uint
})

(define-map user-stats principal {
    items-sold: uint,
    items-bought: uint,
    total-earned: uint,
    total-spent: uint,
    reputation: uint
})

(define-map escrow-balances principal uint)

;; Private Functions

(define-private (calculate-marketplace-fee (price uint))
    (/ (* price (var-get marketplace-fee)) u10000)
)

(define-private (calculate-royalty (price uint) (royalty-rate uint))
    (/ (* price royalty-rate) u10000)
)

(define-private (get-asset-owner (asset-contract principal) (asset-id uint))
    ;; This would integrate with the NFT contract to get actual owner
    ;; For now, placeholder implementation
    (ok (some tx-sender))
)

(define-private (transfer-asset (asset-contract principal) (asset-id uint) (from principal) (to principal))
    ;; This would call the NFT contract's transfer function
    ;; For now, placeholder implementation
    (ok true)
)

(define-private (update-price-history (asset-contract principal) (asset-id uint) (sale-price uint))
    (let (
        (current-history (default-to 
            {prices: (list), timestamps: (list), average-price: u0}
            (map-get? price-history {asset-contract: asset-contract, asset-id: asset-id})
        ))
        (current-prices (get prices current-history))
        (current-timestamps (get timestamps current-history))
        (updated-prices (unwrap! (as-max-len? (append current-prices sale-price) u10) current-prices))
        (updated-timestamps (unwrap! (as-max-len? (append current-timestamps block-height) u10) current-timestamps))
        (avg-price (/ (fold + updated-prices u0) (len updated-prices)))
    )
        (map-set price-history 
            {asset-contract: asset-contract, asset-id: asset-id}
            {
                prices: updated-prices,
                timestamps: updated-timestamps,
                average-price: avg-price
            }
        )
    )
)

(define-private (update-user-stats (user principal) (action (string-ascii 10)) (amount uint))
    (let (
        (current-stats (default-to 
            {items-sold: u0, items-bought: u0, total-earned: u0, total-spent: u0, reputation: u100}
            (map-get? user-stats user)
        ))
    )
        (if (is-eq action "sell")
            (map-set user-stats user (merge current-stats {
                items-sold: (+ (get items-sold current-stats) u1),
                total-earned: (+ (get total-earned current-stats) amount),
                reputation: (min (+ (get reputation current-stats) u5) u1000)
            }))
            (if (is-eq action "buy")
                (map-set user-stats user (merge current-stats {
                    items-bought: (+ (get items-bought current-stats) u1),
                    total-spent: (+ (get total-spent current-stats) amount),
                    reputation: (min (+ (get reputation current-stats) u2) u1000)
                }))
                false
            )
        )
    )
)

(define-private (distribute-payment (price uint) (seller principal) (asset-contract principal) (asset-id uint))
    (let (
        (marketplace-fee (calculate-marketplace-fee price))
        (royalty-info (map-get? asset-royalties {asset-contract: asset-contract, asset-id: asset-id}))
        (treasury (var-get platform-treasury))
    )
        ;; Calculate royalty if exists
        (let (
            (royalty-amount 
                (match royalty-info
                    info (calculate-royalty price (get royalty-rate info))
                    u0
                ))
            (seller-amount (- (- price marketplace-fee) royalty-amount))
        )
            ;; Transfer marketplace fee to treasury
            (try! (stx-transfer? marketplace-fee tx-sender treasury))
            
            ;; Transfer royalty to creator if applicable
            (if (> royalty-amount u0)
                (match royalty-info
                    info 
                        (begin
                            (try! (stx-transfer? royalty-amount tx-sender (get creator info)))
                            ;; Update developer earnings
                            (let (
                                (dev-stats (map-get? developers (get creator info)))
                            )
                                (match dev-stats
                                    stats (map-set developers (get creator info) 
                                        (merge stats {earnings: (+ (get earnings stats) royalty-amount)}))
                                    false
                                )
                            )
                        )
                    false
                )
                false
            )
            
            ;; Transfer remaining amount to seller
            (try! (stx-transfer? seller-amount tx-sender seller))
            
            (ok seller-amount)
        )
    )
)

;; Read-Only Functions

(define-read-only (get-listing (listing-id uint))
    (map-get? listings listing-id)
)

(define-read-only (get-auction (auction-id uint))
    (map-get? auctions auction-id)
)

(define-read-only (get-bid (auction-id uint) (bidder principal))
    (map-get? bids {auction-id: auction-id, bidder: bidder})
)

(define-read-only (get-developer-info (developer principal))
    (map-get? developers developer)
)

(define-read-only (get-asset-royalty (asset-contract principal) (asset-id uint))
    (map-get? asset-royalties {asset-contract: asset-contract, asset-id: asset-id})
)

(define-read-only (get-price-history (asset-contract principal) (asset-id uint))
    (map-get? price-history {asset-contract: asset-contract, asset-id: asset-id})
)

(define-read-only (get-user-stats (user principal))
    (map-get? user-stats user)
)

(define-read-only (get-marketplace-fee)
    (var-get marketplace-fee)
)

(define-read-only (is-marketplace-paused)
    (var-get marketplace-paused)
)

(define-read-only (calculate-total-cost (price uint))
    (let (
        (fee (calculate-marketplace-fee price))
    )
        (+ price fee)
    )
)

(define-read-only (get-escrow-balance (user principal))
    (default-to u0 (map-get? escrow-balances user))
)

;; Public Functions

(define-public (list-asset 
    (asset-contract principal)
    (asset-id uint)
    (price uint)
    (duration uint)
)
    (begin
        (asserts! (not (var-get marketplace-paused)) ERR-MARKETPLACE-PAUSED)
        (asserts! (>= price MIN-PRICE) ERR-INVALID-PRICE)
        (asserts! (> duration u0) ERR-INVALID-DURATION)
        
        ;; Verify ownership (placeholder - would integrate with NFT contract)
        (asserts! (is-ok (get-asset-owner asset-contract asset-id)) ERR-ASSET-NOT-OWNED)
        
        (let (
            (listing-id (var-get next-listing-id))
            (expires-at (+ block-height duration))
        )
            (map-set listings listing-id {
                seller: tx-sender,
                asset-contract: asset-contract,
                asset-id: asset-id,
                price: price,
                created-at: block-height,
                expires-at: expires-at,
                active: true
            })
            
            (var-set next-listing-id (+ listing-id u1))
            
            (ok listing-id)
        )
    )
)

(define-public (buy-asset (listing-id uint))
    (begin
        (asserts! (not (var-get marketplace-paused)) ERR-MARKETPLACE-PAUSED)
        
        (let (
            (listing (unwrap! (map-get? listings listing-id) ERR-NOT-FOUND))
        )
            (asserts! (get active listing) ERR-NOT-FOUND)
            (asserts! (<= block-height (get expires-at listing)) ERR-AUCTION-ENDED)
            (asserts! (not (is-eq tx-sender (get seller listing))) ERR-UNAUTHORIZED)
            
            (let (
                (price (get price listing))
                (seller (get seller listing))
                (asset-contract (get asset-contract listing))
                (asset-id (get asset-id listing))
                (sale-id (var-get next-listing-id))
            )
                ;; Handle payment distribution
                (try! (distribute-payment price seller asset-contract asset-id))
                
                ;; Transfer asset (placeholder)
                (try! (transfer-asset asset-contract asset-id seller tx-sender))
                
                ;; Mark listing as inactive
                (map-set listings listing-id (merge listing {active: false}))
                
                ;; Record sale
                (map-set sales-history sale-id {
                    asset-contract: asset-contract,
                    asset-id: asset-id,
                    seller: seller,
                    buyer: tx-sender,
                    price: price,
                    sale-type: "listing",
                    timestamp: block-height
                })
                
                ;; Update statistics
                (update-price-history asset-contract asset-id price)
                (update-user-stats seller "sell" price)
                (update-user-stats tx-sender "buy" price)
                
                (ok sale-id)
            )
        )
    )
)

(define-public (create-auction 
    (asset-contract principal)
    (asset-id uint)
    (starting-price uint)
    (duration uint)
)
    (begin
        (asserts! (not (var-get marketplace-paused)) ERR-MARKETPLACE-PAUSED)
        (asserts! (>= starting-price MIN-PRICE) ERR-INVALID-PRICE)
        (asserts! (and (>= duration MIN-AUCTION-DURATION) (<= duration MAX-AUCTION-DURATION)) ERR-INVALID-DURATION)
        
        ;; Verify ownership (placeholder)
        (asserts! (is-ok (get-asset-owner asset-contract asset-id)) ERR-ASSET-NOT-OWNED)
        
        (let (
            (auction-id (var-get next-auction-id))
            (ends-at (+ block-height duration))
        )
            (map-set auctions auction-id {
                seller: tx-sender,
                asset-contract: asset-contract,
                asset-id: asset-id,
                starting-price: starting-price,
                current-bid: starting-price,
                highest-bidder: none,
                started-at: block-height,
                ends-at: ends-at,
                ended: false,
                reserve-met: false
            })
            
            (var-set next-auction-id (+ auction-id u1))
            
            (ok auction-id)
        )
    )
)

(define-public (place-bid (auction-id uint) (bid-amount uint))
    (begin
        (asserts! (not (var-get marketplace-paused)) ERR-MARKETPLACE-PAUSED)
        
        (let (
            (auction (unwrap! (map-get? auctions auction-id) ERR-NOT-FOUND))
        )
            (asserts! (not (get ended auction)) ERR-AUCTION-ENDED)
            (asserts! (<= block-height (get ends-at auction)) ERR-AUCTION-ENDED)
            (asserts! (not (is-eq tx-sender (get seller auction))) ERR-UNAUTHORIZED)
            
            (let (
                (current-bid (get current-bid auction))
                (min-bid (+ current-bid (/ (* current-bid BID-INCREMENT-RATE) u10000)))
                (previous-bidder (get highest-bidder auction))
            )
                (asserts! (>= bid-amount min-bid) ERR-INVALID-BID)
                
                ;; Refund previous bidder if exists
                (match previous-bidder
                    prev-bidder 
                        (try! (stx-transfer? current-bid (as-contract tx-sender) prev-bidder))
                    true
                )
                
                ;; Hold new bid in escrow
                (try! (stx-transfer? bid-amount tx-sender (as-contract tx-sender)))
                
                ;; Record bid
                (map-set bids {auction-id: auction-id, bidder: tx-sender} {
                    amount: bid-amount,
                    timestamp: block-height
                })
                
                ;; Update auction
                (map-set auctions auction-id (merge auction {
                    current-bid: bid-amount,
                    highest-bidder: (some tx-sender),
                    reserve-met: (>= bid-amount (get starting-price auction))
                }))
                
                (ok true)
            )
        )
    )
)

(define-public (finalize-auction (auction-id uint))
    (begin
        (let (
            (auction (unwrap! (map-get? auctions auction-id) ERR-NOT-FOUND))
        )
            (asserts! (> block-height (get ends-at auction)) ERR-AUCTION-ACTIVE)
            (asserts! (not (get ended auction)) ERR-AUCTION-ENDED)
            
            (let (
                (seller (get seller auction))
                (asset-contract (get asset-contract auction))
                (asset-id (get asset-id auction))
                (final-bid (get current-bid auction))
                (winner (get highest-bidder auction))
                (sale-id (var-get next-listing-id))
            )
                ;; Check if reserve was met and there's a winner
                (if (and (get reserve-met auction) (is-some winner))
                    (let (
                        (winning-bidder (unwrap! winner ERR-NOT-FOUND))
                    )
                        ;; Distribute payment
                        (try! (as-contract (distribute-payment final-bid seller asset-contract asset-id)))
                        
                        ;; Transfer asset
                        (try! (transfer-asset asset-contract asset-id seller winning-bidder))
                        
                        ;; Record sale
                        (map-set sales-history sale-id {
                            asset-contract: asset-contract,
                            asset-id: asset-id,
                            seller: seller,
                            buyer: winning-bidder,
                            price: final-bid,
                            sale-type: "auction",
                            timestamp: block-height
                        })
                        
                        ;; Update statistics
                        (update-price-history asset-contract asset-id final-bid)
                        (update-user-stats seller "sell" final-bid)
                        (update-user-stats winning-bidder "buy" final-bid)
                    )
                    ;; Return asset to seller if reserve not met
                    (match winner
                        bidder (try! (as-contract (stx-transfer? final-bid tx-sender bidder)))
                        true
                    )
                )
                
                ;; Mark auction as ended
                (map-set auctions auction-id (merge auction {ended: true}))
                
                (ok true)
            )
        )
    )
)

(define-public (cancel-listing (listing-id uint))
    (begin
        (let (
            (listing (unwrap! (map-get? listings listing-id) ERR-NOT-FOUND))
        )
            (asserts! (is-eq tx-sender (get seller listing)) ERR-UNAUTHORIZED)
            (asserts! (get active listing) ERR-NOT-FOUND)
            
            (map-set listings listing-id (merge listing {active: false}))
            (ok true)
        )
    )
)

(define-public (register-developer (name (string-ascii 50)) (royalty-rate uint))
    (begin
        (asserts! (<= royalty-rate u1000) ERR-INVALID-PRICE) ;; Max 10% royalty
        (asserts! (is-none (map-get? developers tx-sender)) ERR-ALREADY-EXISTS)
        
        (map-set developers tx-sender {
            name: name,
            royalty-rate: royalty-rate,
            earnings: u0,
            assets-created: u0,
            active: true
        })
        
        (ok true)
    )
)

(define-public (set-asset-royalty 
    (asset-contract principal)
    (asset-id uint)
    (royalty-rate uint)
)
    (begin
        (asserts! (is-some (map-get? developers tx-sender)) ERR-UNAUTHORIZED)
        (asserts! (<= royalty-rate u1000) ERR-INVALID-PRICE)
        
        (map-set asset-royalties 
            {asset-contract: asset-contract, asset-id: asset-id}
            {creator: tx-sender, royalty-rate: royalty-rate}
        )
        
        ;; Update developer stats
        (let (
            (dev-stats (unwrap! (map-get? developers tx-sender) ERR-UNAUTHORIZED))
        )
            (map-set developers tx-sender 
                (merge dev-stats {assets-created: (+ (get assets-created dev-stats) u1)})
            )
        )
        
        (ok true)
    )
)

;; Admin Functions

(define-public (set-marketplace-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (asserts! (<= new-fee u1000) ERR-INVALID-PRICE) ;; Max 10%
        (var-set marketplace-fee new-fee)
        (ok new-fee)
    )
)

(define-public (pause-marketplace)
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (var-set marketplace-paused true)
        (ok true)
    )
)

(define-public (unpause-marketplace)
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (var-set marketplace-paused false)
        (ok true)
    )
)

(define-public (set-treasury (new-treasury principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (var-set platform-treasury new-treasury)
        (ok new-treasury)
    )
)
