module common

import msgpack
import std/num/int32
import zset


pub type to-backend
  FetchPersons
  AddPerson(v : person)

pub type to-frontend
  PersonsFetched(value : list<person>)


pub struct person
  name : string
  age  : int32
  tags : list<string>



// ----------- Codecs and cmp functions -------------------------

  
pub val person/codec : codec<person> =
  // msgpack/r-3/record inferred type with namespace (uses overloading)
  record(Person)
    .field("name", string, name)
    .field("age",  int32,  age)
    .field("tags", list(string), tags)
    .finish

pub fun person/show(v : person) : string
  "Person("
    ++"name: "++v.name++", "
    ++"age: "++v.age.int.show++", "
    ++"tags: "++v.tags.show
    ++")"

pub fun cmp(a : person,b:person)
  a.name.cmp(b.name)


fun to-backend/matcher(fetchPersons, addPerson, s : to-backend) : value
  match s
    FetchPersons() -> fetchPersons()
    AddPerson(v) -> addPerson(v)

pub val to-backend/codec : codec<to-backend> =
  custom()
  .variant("FetchPersons", FetchPersons)
  .variant("AddPerson", AddPerson, person/codec)
  .finish



fun to-frontend/matcher(personsFetched, s : to-frontend) : value
  match s
    PersonsFetched(r) -> personsFetched(r)

pub val to-frontend/codec : codec<to-frontend> =
  custom(to-frontend/matcher)
  .variant("PersonsFetched", PersonsFetched, list(person/codec))
  .finish


pub fun zset/codec(?a/codec : codec<a> ) : codec<zset<a>>
  // list()
  // msgpack/r-3/record inferred type with namespace (uses overloading)
  record(Zset)
    .field("items", list(pair(a/codec, int)), items)
    .finish


