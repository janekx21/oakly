module common
import msgpack
import std/num/int32
import zset

pub type to-backend
  NoOpB

pub type to-frontend
  NoOpF


// Essential state

 
alias address = string
alias agent = string
alias name = string
alias price = float64

alias filename = string
alias date = string

pub type room-type
  Kitchen
  Bathroom
  Living-room

pub type price-band
  Low
  Med
  High
  Premium

pub type area-code
  City
  Suburban
  Rural

pub type speed-band
 Very-fast
 Fast
 Medium
 Slow
 Very-slow

pub struct property
  address:address
  price:price
  photo:filename
  agent:agent
  date-registered:date 

pub struct offer
  address:address
  offer-price:price
  offer-date:date
  bidder-name:name
  bidder-address:address
  
pub struct decision
  address:address
  offer-date:date
  bidder-name:name
  bidder-address:address
  decision-date:date
  accepted:bool

pub struct room
  address:address
  room-name:string
  width:float64
  breadth:float64
  type':room-type

pub struct floor
  address:address
  room-name:string
  floor:int

pub struct commission
  price-band:price-band
  area-code:area-code
  sale-speed:speed-band
  commission:float64

// Essential logic

// Converts a price into a price-band (which will be used in the commission calculations)
fun price-band-for-price(price : price) : price-band
  Low

// Converts an address into an area-code
fun area-code-for-address(address:address) : area-code
  City

// Converts a pair of dates into a speed-band (reflecting
// the speed of sale after taking into account the time of year)
fun dates-to-speed-band(start:date, end:date) : speed-band
  Fast




pub fun zset/codec(?a/codec : codec<a> ) : codec<zset<a>>
  record(Zset)
    .field("items", list(pair(a/codec, int)), items)
    .finish
