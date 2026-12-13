// GENERATED from common.kk - do not edit
module common-gen

import msgpack
import std/num/int32
import zset
import common

pub val person/codec : codec<person> =
  record(Person)
    .field("name", msgpack/string, name)
    .field("age", msgpack/int32, age)
    .field("tags", list(msgpack/string), tags)
    .field("hair-color", msgpack/string, hair-color)
    .finish

pub fun person/show(v : person) : string
  "Person("
    ++"name: "++v.name++", "
    ++"age: "++v.age.int.show++", "
    ++"tags: "++v.tags.show++", "
    ++"hair-color: "++v.hair-color
    ++")"

pub fun person/cmp(a : person, b : person)
  a.name.cmp(b.name)

fun to-backend/matcher(on-fetchPersons, on-addPerson, on-removePerson, s : to-backend) : value
  match s
    FetchPersons() -> on-fetchPersons()
    AddPerson(v) -> on-addPerson(v)
    RemovePerson(v) -> on-removePerson(v)

pub val to-backend/codec : codec<to-backend> =
  custom(to-backend/matcher)
  .variant("FetchPersons", FetchPersons)
  .variant("AddPerson", AddPerson, person/codec)
  .variant("RemovePerson", RemovePerson, person/codec)
  .finish

fun to-frontend/matcher(on-personsFetched, s : to-frontend) : value
  match s
    PersonsFetched(v) -> on-personsFetched(v)

pub val to-frontend/codec : codec<to-frontend> =
  custom(to-frontend/matcher)
  .variant("PersonsFetched", PersonsFetched, list(person/codec))
  .finish
