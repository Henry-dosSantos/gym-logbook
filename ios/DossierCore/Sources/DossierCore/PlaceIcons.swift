import Foundation

/// An icon a place can have: its SF Symbol, what it is called, and the words that find it.
public struct PlaceIcon: Identifiable, Equatable, Sendable {
    public let symbol: String
    public let name: String
    let words: [String]
    public var id: String { symbol }

    fileprivate init?(_ line: Substring) {
        let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3 else { return nil }
        symbol = parts[0]
        name = parts[1]
        words = (parts[1] + " " + parts[2]).lowercased().split(separator: " ").map(String.init)
    }

    /// Every icon, likeliest for a place to train first.
    ///
    /// Before adding one, run tools/UICheck/place-icons.swift on a Mac: it finds names Apple doesn't have and icons too
    /// wide for the place button. Apple allows some symbols only for its own products (iPhone, AirPods, iCloud): none here.
    public static let all: [PlaceIcon] = catalog.split(separator: "\n").compactMap { PlaceIcon($0) }
    private static let known = Set(all.map(\.symbol))

    /// Whether this version of the app has it: a backup can come from a newer one.
    static func has(_ symbol: String) -> Bool { known.contains(symbol) }

    /// The icons with a word starting with each word typed; all of them for an empty search.
    public static func matching(_ typed: String) -> [PlaceIcon] {
        let typed = typed.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return typed.isEmpty ? all : all.filter { icon in typed.allSatisfy { t in icon.words.contains { $0.hasPrefix(t) } } }
    }

    // symbol|name|other words
    private static let catalog = """
    dumbbell|Dumbbell|gym weights lift fitness
    house|House|home
    building.2|Buildings|apartment city condo office tower
    mappin|Pin|map place location spot
    building|Building|office work apartment tower
    building.columns|Columns|school university college campus museum bank
    house.lodge|Lodge|cabin mountain home
    tent|Tent|camp camping outdoors travel
    bed.double|Bed|hotel bedroom room sleep travel
    sofa|Sofa|couch living room home
    door.garage.closed|Garage|home door
    door.left.hand.closed|Door|room home
    key|Key|home hotel lock
    storefront|Shop|store market mall
    cross.case|Medical case|physio clinic hospital doctor rehab
    stethoscope|Stethoscope|physio clinic hospital doctor rehab
    graduationcap|Graduation cap|school university college campus student
    backpack|Backpack|school travel bag hiking
    briefcase|Briefcase|work office job business
    suitcase|Suitcase|travel trip vacation hotel
    suitcase.rolling|Rolling suitcase|travel trip vacation hotel airport
    person|Person|me friend trainer
    person.2|Two people|friends partner family trainer
    person.3|Group|friends family team class people
    figure.stand|Standing|person body
    figure.walk|Walk|walking steps outdoors
    figure.run|Run|running cardio track
    figure.run.treadmill|Treadmill|running cardio machine
    figure.strengthtraining.traditional|Lifting|weights barbell gym strength squat
    figure.strengthtraining.functional|Kettlebell|weights strength functional crossfit
    figure.highintensity.intervaltraining|Intervals|hiit crossfit cardio class
    figure.core.training|Core|abs floor class
    figure.pilates|Pilates|class studio reformer
    figure.yoga|Yoga|class studio stretch
    figure.mind.and.body|Meditation|mind yoga calm studio
    figure.flexibility|Stretching|mobility flexibility yoga
    figure.cooldown|Cooldown|stretch mobility
    figure.gymnastics|Gymnastics|rings bar calisthenics
    figure.play|Play|playground park calisthenics
    figure.climbing|Climbing|boulder wall rock
    figure.boxing|Boxing|fight ring punch
    figure.kickboxing|Kickboxing|fight kick muay thai
    figure.martial.arts|Martial arts|karate bjj judo jiu jitsu fight dojo
    figure.wrestling|Wrestling|fight bjj mat jiu jitsu
    figure.dance|Dance|studio class
    figure.stairs|Stairs|climb steps stadium
    figure.stair.stepper|Stair climber|stepper cardio machine
    figure.elliptical|Elliptical|cardio machine
    figure.rower|Rower|rowing cardio machine
    figure.indoor.cycle|Spin bike|cycling cardio class indoor
    figure.outdoor.cycle|Cycling|bike ride road
    figure.pool.swim|Pool|swim swimming laps
    figure.open.water.swim|Open water|swim swimming lake sea
    figure.hiking|Hiking|trail mountain walk
    figure.jumprope|Jump rope|skipping cardio
    figure.track.and.field|Track|running sprint athletics stadium
    figure.basketball|Basketball player|court hoop
    figure.tennis|Tennis player|court racket
    figure.pickleball|Pickleball|court paddle
    figure.volleyball|Volleyball player|court beach
    figure.indoor.soccer|Soccer player|football pitch
    figure.american.football|Football player|field
    figure.golf|Golf|course club
    figure.skiing.downhill|Skiing|snow mountain winter
    figure.snowboarding|Snowboarding|snow mountain winter
    figure.surfing|Surfing|beach sea wave
    figure.ice.skating|Skating|rink ice hockey
    figure.archery|Archery|bow range
    figure.fencing|Fencing|sword
    sportscourt|Court|field pitch stadium sports
    basketball|Basketball|ball court sports
    soccerball|Soccer ball|football sports pitch
    football|Football|ball sports field
    baseball|Baseball|ball sports field
    tennisball|Tennis ball|sports court
    tennis.racket|Tennis racket|sports court squash
    volleyball|Volleyball|ball sports court
    figure.bowling|Bowling|alley ball
    hockey.puck|Hockey puck|ice rink sports
    skateboard|Skateboard|skate park
    skis|Skis|snow winter mountain
    snowboard|Snowboard|snow winter mountain
    surfboard|Surfboard|beach sea wave
    trophy|Trophy|win cup competition meet
    medal|Medal|win competition meet award
    flag|Flag|goal finish country
    flag.checkered|Checkered flag|finish race
    target|Target|goal aim
    scope|Crosshair|target aim
    stopwatch|Stopwatch|time timer
    timer|Timer|time rest
    heart|Heart|love favorite health
    bolt|Bolt|lightning power energy electric fast
    flame|Flame|fire hot burn
    star|Star|favorite best
    sparkles|Sparkles|new clean magic
    crown|Crown|king queen best
    shield|Shield|protect base police
    bicycle|Bicycle|bike cycling ride
    car|Car|garage drive
    truck.box|Truck|van drive
    bus|Bus|travel transit
    tram|Train|tram travel transit station
    airplane|Airplane|plane travel trip airport flight
    ferry|Ship|ferry boat navy cruise
    sailboat|Sailboat|boat sea lake
    fuelpump|Fuel pump|gas station
    parkingsign|Parking|car lot garage
    road.lanes|Road|street highway
    tree|Tree|park outdoors nature woods
    leaf|Leaf|park nature garden outdoors
    mountain.2|Mountains|outdoors hike nature ski
    beach.umbrella|Beach umbrella|vacation sea sand
    water.waves|Waves|sea beach lake pool ocean
    drop|Drop|water sweat
    sun.max|Sun|outdoors summer day
    sunrise|Sunrise|morning early
    sunset|Sunset|evening
    moon|Moon|night late
    moon.stars|Moon and stars|night late
    cloud|Cloud|weather sky
    cloud.rain|Rain|weather cloud
    snowflake|Snowflake|winter cold snow ice
    wind|Wind|weather air
    tornado|Tornado|storm weather
    umbrella|Umbrella|rain weather
    globe|Globe|world travel abroad
    map|Map|travel place
    location|Location arrow|place near
    signpost.right|Signpost|trail road place
    safari|Compass|travel direction
    binoculars|Binoculars|outdoors look
    camera|Camera|photo
    photo|Picture|image photo
    pawprint|Paw|dog cat pet animal
    dog|Dog|pet animal
    cat|Cat|pet animal
    bird|Bird|animal
    fish|Fish|animal sea
    tortoise|Tortoise|animal slow
    hare|Hare|animal fast rabbit
    lizard|Lizard|animal
    ant|Ant|animal bug
    ladybug|Ladybug|animal bug
    cup.and.saucer|Coffee|cafe tea cup
    mug|Mug|coffee tea cup
    fork.knife|Fork and knife|food restaurant kitchen
    wineglass|Wine glass|bar drink
    birthday.cake|Cake|birthday food
    carrot|Carrot|food vegetable
    takeoutbag.and.cup.and.straw|Takeout|food drink
    waterbottle|Water bottle|drink hydrate
    refrigerator|Fridge|kitchen food
    bathtub|Bathtub|bath spa bathroom recovery
    shower|Shower|bathroom locker
    washer|Washer|laundry basement
    fireplace|Fireplace|home living room
    lamp.desk|Desk lamp|office study light
    lightbulb|Light bulb|idea light
    chair|Chair|room office
    chair.lounge|Lounge chair|patio pool relax
    cabinet|Cabinet|room office
    stairs|Staircase|steps basement home
    fence|Fence|yard backyard garden outdoors
    wrench.adjustable|Wrench|tools garage workshop
    hammer|Hammer|tools garage workshop
    screwdriver|Screwdriver|tools garage workshop
    gearshape|Gear|machine settings workshop
    paintbrush|Paintbrush|art studio
    scissors|Scissors|barber craft
    shippingbox|Box|warehouse storage crossfit
    archivebox|Archive box|storage basement
    basket|Basket|shop store
    cart|Cart|shop store
    bag|Bag|shop store
    handbag|Handbag|shop bag
    creditcard|Card|bank pay membership
    ticket|Ticket|event pass
    tag|Tag|label price
    gift|Gift|present birthday
    party.popper|Party|celebrate
    balloon|Balloon|party birthday
    books.vertical|Books|library school study
    book|Book|library school read
    book.closed|Closed book|library school read
    pencil|Pencil|write school
    newspaper|Newspaper|news read
    envelope|Envelope|mail letter
    phone|Phone|call
    desktopcomputer|Computer|office desk work
    tv|TV|screen living room
    gamecontroller|Game controller|games play
    headphones|Headphones|music
    guitars|Guitars|music band
    pianokeys|Piano|music keys
    music.note|Music note|song
    music.mic|Microphone|music sing stage
    theatermasks|Theater masks|drama stage
    film|Film|movie cinema
    popcorn|Popcorn|movie cinema food
    puzzlepiece|Puzzle piece|game
    dice|Dice|game luck
    die.face.5|Die|game luck
    suit.spade|Spade|cards game
    suit.club|Club|cards game
    suit.diamond|Diamond suit|cards game
    diamond|Diamond|shape
    circle|Circle|shape round
    square|Square|shape
    triangle|Triangle|shape
    hexagon|Hexagon|shape
    seal|Seal|badge shape
    infinity|Infinity|loop forever
    number|Number sign|hash
    asterisk|Asterisk|star
    bell|Bell|alarm ring
    clock|Clock|time
    alarm|Alarm clock|time morning early
    calendar|Calendar|date day
    lock|Lock|private secret
    eye|Eye|look see
    brain|Brain|mind head
    lungs|Lungs|breath cardio
    figure.roll|Wheelchair|accessible
    face.smiling|Smile|happy face
    hand.thumbsup|Thumbs up|good like
    hand.raised|Hand|stop high five
    shoe|Shoe|running walking
    tshirt|T-shirt|clothes shirt team
    hanger|Hanger|clothes closet locker
    eyeglasses|Glasses|look
    sunglasses|Sunglasses|summer beach
    comb|Comb|hair barber
    atom|Atom|science lab
    flask|Flask|science lab chemistry
    testtube.2|Test tubes|science lab
    cube|Cube|box shape
    antenna.radiowaves.left.and.right|Antenna|radio signal
    paperplane|Paper plane|send travel
    anchor|Anchor|navy boat harbor sea
    powerplug|Plug|power electric
    battery.100percent|Battery|power energy
    figure.2|Pair|partner friends people
    figure.2.and.child.holdinghands|Family|kids parents children home
    figure.and.child.holdinghands|Parent and child|kids family
    stroller|Stroller|baby kids family
    teddybear|Teddy bear|kids baby toy
    """
}
