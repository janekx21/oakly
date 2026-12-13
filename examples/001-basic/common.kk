module common
import msgpack
import std/num/int32
import zset

pub type to-backend
  FetchPersons
  AddPerson(v : person)
  RemovePerson( v : person )

pub type to-frontend
  PersonsFetched(value : list<person>)


pub struct person
  name : string
  age  : int32
  tags : list<string>
  hair-color : string

pub fun zset/codec(?a/codec : codec<a> ) : codec<zset<a>>
  // list()
  // msgpack/r-3/record inferred type with namespace (uses overloading)
  record(Zset)
    .field("items", list(pair(a/codec, int)), items)
    .finish
