// GENERATED from common.kk - do not edit
module common-gen

import msgpack
import std/num/int32
import zset
import common

pub val commission/codec : codec<commission> =
  record(Commission)
    .field("price-band", price-band/codec, price-band)
    .field("area-code", area-code/codec, area-code)
    .field("sale-speed", speed-band/codec, sale-speed)
    .field("commission", float64, commission)
    .finish

pub fun commission/show(v : commission) : string
  "Commission("
    ++"price-band: "++v.price-band.show++", "
    ++"area-code: "++v.area-code.show++", "
    ++"sale-speed: "++v.sale-speed.show++", "
    // ++"commission: "++v.commission.show
    ++")"

pub fun commission/cmp(a : commission, b : commission) : order
  a.price-band.cmp(b.price-band)

pub val decision/codec : codec<decision> =
  record(Decision)
    .field("address", msgpack/string, address)
    .field("offer-date", msgpack/string, offer-date)
    .field("bidder-name", msgpack/string, bidder-name)
    .field("bidder-address", msgpack/string, bidder-address)
    .field("decision-date", msgpack/string, decision-date)
    .field("accepted", msgpack/bool, accepted)
    .finish

pub fun decision/show(v : decision) : string
  "Decision("
    ++"address: "++v.address++", "
    ++"offer-date: "++v.offer-date++", "
    ++"bidder-name: "++v.bidder-name++", "
    ++"bidder-address: "++v.bidder-address++", "
    ++"decision-date: "++v.decision-date++", "
    ++"accepted: "++v.accepted.show
    ++")"

pub fun decision/cmp(a : decision, b : decision) : order
  a.address.string/cmp(b.address)

pub val floor/codec : codec<floor> =
  record(Floor)
    .field("address", msgpack/string, address)
    .field("room-name", msgpack/string, room-name)
    .field("floor", msgpack/int, floor)
    .finish

pub fun floor/show(v : floor) : string
  "Floor("
    ++"address: "++v.address++", "
    ++"room-name: "++v.room-name++", "
    ++"floor: "++v.floor.show
    ++")"

pub fun floor/cmp(a : floor, b : floor) : order
  a.address.cmp(b.address)

pub val offer/codec : codec<offer> =
  record(Offer)
    .field("address", msgpack/string, address)
    .field("offer-price", float64, offer-price)
    .field("offer-date", msgpack/string, offer-date)
    .field("bidder-name", msgpack/string, bidder-name)
    .field("bidder-address", msgpack/string, bidder-address)
    .finish

pub fun offer/show(v : offer) : string
  "Offer("
    ++"address: "++v.address++", "
    // ++"offer-price: "++v.offer-price.show++", "
    ++"offer-date: "++v.offer-date++", "
    ++"bidder-name: "++v.bidder-name++", "
    ++"bidder-address: "++v.bidder-address
    ++")"

pub fun offer/cmp(a : offer, b : offer) : order
  a.address.cmp(b.address)

pub val property/codec : codec<property> =
  record(Property)
    .field("address", msgpack/string, address)
    .field("price", float64, price)
    .field("photo", msgpack/string, photo)
    .field("agent", msgpack/string, agent)
    .field("date-registered", msgpack/string, date-registered)
    .finish

pub fun property/show(v : property) : string
  "Property("
    ++"address: "++v.address++", "
    // ++"price: "++v.price.show++", "
    ++"photo: "++v.photo++", "
    ++"agent: "++v.agent++", "
    ++"date-registered: "++v.date-registered
    ++")"

pub fun property/cmp(a : property, b : property) : order
  a.address.cmp(b.address)

pub val room/codec : codec<room> =
  record(Room)
    .field("address", msgpack/string, address)
    .field("room-name", msgpack/string, room-name)
    .field("width", float64, width)
    .field("breadth", float64, breadth)
    .field("type'", room-type/codec, type')
    .finish

pub fun room/show(v : room) : string
  "Room("
    ++"address: "++v.address++", "
    ++"room-name: "++v.room-name++", "
    // ++"width: "++v.width.show++", "
    // ++"breadth: "++v.breadth.show++", "
    ++"type': "++v.type'.show
    ++")"

pub fun room/cmp(a : room, b : room) : order
  a.address.cmp(b.address)

fun area-code/matcher(on-city, on-suburban, on-rural, s : area-code) : value
  match s
    City() -> on-city()
    Suburban() -> on-suburban()
    Rural() -> on-rural()

pub val area-code/codec : codec<area-code> =
  custom(area-code/matcher)
  .variant("City", City)
  .variant("Suburban", Suburban)
  .variant("Rural", Rural)
  .finish

pub fun area-code/show(s : area-code) : string
  match s
    City() -> "City"
    Suburban() -> "Suburban"
    Rural() -> "Rural"

fun area-code/rank(s : area-code) : int
  match s
    City() -> 0
    Suburban() -> 1
    Rural() -> 2

pub fun area-code/cmp(a : area-code, b : area-code) : order
  match (a, b)
    (City(), City()) -> Eq
    (Suburban(), Suburban()) -> Eq
    (Rural(), Rural()) -> Eq
    _ -> a.area-code/rank.cmp(b.area-code/rank)

fun price-band/matcher(on-low, on-med, on-high, on-premium, s : price-band) : value
  match s
    Low() -> on-low()
    Med() -> on-med()
    High() -> on-high()
    Premium() -> on-premium()

pub val price-band/codec : codec<price-band> =
  custom(price-band/matcher)
  .variant("Low", Low)
  .variant("Med", Med)
  .variant("High", High)
  .variant("Premium", Premium)
  .finish

pub fun price-band/show(s : price-band) : string
  match s
    Low() -> "Low"
    Med() -> "Med"
    High() -> "High"
    Premium() -> "Premium"

fun price-band/rank(s : price-band) : int
  match s
    Low() -> 0
    Med() -> 1
    High() -> 2
    Premium() -> 3

pub fun price-band/cmp(a : price-band, b : price-band) : order
  match (a, b)
    (Low(), Low()) -> Eq
    (Med(), Med()) -> Eq
    (High(), High()) -> Eq
    (Premium(), Premium()) -> Eq
    _ -> a.price-band/rank.cmp(b.price-band/rank)

fun speed-band/matcher(on-very-fast, on-fast, on-medium, on-slow, on-very-slow, s : speed-band) : value
  match s
    Very-fast() -> on-very-fast()
    Fast() -> on-fast()
    Medium() -> on-medium()
    Slow() -> on-slow()
    Very-slow() -> on-very-slow()

pub val speed-band/codec : codec<speed-band> =
  custom(speed-band/matcher)
  .variant("Very-fast", Very-fast)
  .variant("Fast", Fast)
  .variant("Medium", Medium)
  .variant("Slow", Slow)
  .variant("Very-slow", Very-slow)
  .finish

pub fun speed-band/show(s : speed-band) : string
  match s
    Very-fast() -> "Very-fast"
    Fast() -> "Fast"
    Medium() -> "Medium"
    Slow() -> "Slow"
    Very-slow() -> "Very-slow"

fun speed-band/rank(s : speed-band) : int
  match s
    Very-fast() -> 0
    Fast() -> 1
    Medium() -> 2
    Slow() -> 3
    Very-slow() -> 4

pub fun speed-band/cmp(a : speed-band, b : speed-band) : order
  match (a, b)
    (Very-fast(), Very-fast()) -> Eq
    (Fast(), Fast()) -> Eq
    (Medium(), Medium()) -> Eq
    (Slow(), Slow()) -> Eq
    (Very-slow(), Very-slow()) -> Eq
    _ -> a.speed-band/rank.cmp(b.speed-band/rank)

fun room-type/matcher(on-kitchen, on-bathroom, on-living-room, s : room-type) : value
  match s
    Kitchen() -> on-kitchen()
    Bathroom() -> on-bathroom()
    Living-room() -> on-living-room()

pub val room-type/codec : codec<room-type> =
  custom(room-type/matcher)
  .variant("Kitchen", Kitchen)
  .variant("Bathroom", Bathroom)
  .variant("Living-room", Living-room)
  .finish

pub fun room-type/show(s : room-type) : string
  match s
    Kitchen() -> "Kitchen"
    Bathroom() -> "Bathroom"
    Living-room() -> "Living-room"

fun room-type/rank(s : room-type) : int
  match s
    Kitchen() -> 0
    Bathroom() -> 1
    Living-room() -> 2

pub fun room-type/cmp(a : room-type, b : room-type) : order
  match (a, b)
    (Kitchen(), Kitchen()) -> Eq
    (Bathroom(), Bathroom()) -> Eq
    (Living-room(), Living-room()) -> Eq
    _ -> a.room-type/rank.cmp(b.room-type/rank)

fun to-backend/matcher(on-noOpB, s : to-backend) : value
  match s
    NoOpB() -> on-noOpB()

pub val to-backend/codec : codec<to-backend> =
  custom(to-backend/matcher)
  .variant("NoOpB", NoOpB)
  .finish

pub fun to-backend/show(s : to-backend) : string
  match s
    NoOpB() -> "NoOpB"

pub fun to-backend/cmp(a : to-backend, b : to-backend) : order
  match (a, b)
    (NoOpB(), NoOpB()) -> Eq

fun to-frontend/matcher(on-noOpF, s : to-frontend) : value
  match s
    NoOpF() -> on-noOpF()

pub val to-frontend/codec : codec<to-frontend> =
  custom(to-frontend/matcher)
  .variant("NoOpF", NoOpF)
  .finish

pub fun to-frontend/show(s : to-frontend) : string
  match s
    NoOpF() -> "NoOpF"

pub fun to-frontend/cmp(a : to-frontend, b : to-frontend) : order
  match (a, b)
    (NoOpF(), NoOpF()) -> Eq
