# Original FRILLION clues, oblique to obvious, each with one small free hint.
# {D} director, {Y} year, {A1} {A2} {A3} billed cast: filled in from TMDB by build.py, never typed.
# F(title, year, clues, hints, aliases=[], series=None)
FILMS = []
def F(title, year, clues, hints, aliases=(), series=None):
    FILMS.append(dict(title=title, year=year, clues=clues, hints=hints, aliases=list(aliases), series=series))

F("Inception", 2010, [
 "A team is hired for the opposite of its usual crime: leaving something behind instead of taking it.",
 "The man in charge can't go home to his children, and his late wife keeps sabotaging the work.",
 "Falling is the way out, music is the warning, and time stretches the further in you go.",
 "{D} released it in {Y}, with a hallway fight filmed in a rotating set.",
 "{A1} leads as Cobb, who carries a small spinning top."],
 ["The job happens on a long flight.", "An architecture student designs the settings.", "Each member keeps a personal token.", "Paris folds over on itself.", "The target is heir to an energy empire."])
F("The Matrix", 1999, [
 "An office worker with a secret night-time life learns that his whole city is a kind of cage.",
 "Strangers in dark glasses have been searching for him, and one of them believes he was foretold.",
 "Two pills are offered. One ends the story; the other shows how deep it goes.",
 "Slow-motion bullets and green falling code made it the talk of {Y}.",
 "{A1} plays Neo, with {A2} as Morpheus."],
 ["A ringing telephone is a way out.", "He is told to follow a white rabbit.", "Kung fu takes seconds to learn.", "The hunters all wear the same suit.", "A visit to an oracle involves cookies."], series="Matrix")
F("Titanic", 1997, [
 "An elderly woman tells treasure hunters about a drawing, a necklace and four days she never forgot.",
 "She was travelling to a marriage she dreaded; he won his passage in a card game.",
 "They meet at the stern, dance below decks, and time runs out in freezing water.",
 "{D} won Best Director for it, after building the ship nearly full size.",
 "{A1} is Jack and {A2} is Rose."],
 ["The jewel is a blue diamond.", "The story opens on a submersible.", "The band keeps playing.", "Its theme song belongs to Celine Dion.", "The voyage was meant to end in New York."])
F("Jurassic Park", 1993, [
 "Experts are invited to approve a tourist attraction a few days before anyone else may see it.",
 "Two children, a lawyer and a sceptical mathematician are on the tour when the power goes off.",
 "A ripple in a cup of water is the first sign of what has left its paddock.",
 "{D} mixed full-size robotics with early digital creatures in {Y}.",
 "{A1} and {A2} play the scientists who dig up fossils for a living."],
 ["It takes place on an island.", "The key ingredient came from mosquitoes in amber.", "An employee hides embryos in a shaving-foam can.", "The kitchen is the worst place to hide.", "The host insists he spared no expense."], series="Jurassic")
F("The Dark Knight", 2008, [
 "A criminal with no known name burns his own share of the money, because the money was never the point.",
 "A crusading prosecutor, a tired policeman and a man in disguise agree to work together.",
 "Two ferries are given one terrible choice, and a coin starts deciding who lives.",
 "{D} shot parts of it on IMAX cameras for its {Y} release.",
 "{A1} wears the cape; {A2} won an Oscar as the Joker."],
 ["It opens with a bank robbery in clown masks.", "A pencil is made to vanish.", "The city was filmed largely in Chicago.", "A lorry flips end over end.", "The prosecutor is Harvey Dent."], aliases=["Batman The Dark Knight"], series="Batman")
F("Interstellar", 2014, [
 "A farmer who used to fly is handed one more mission, and it will cost him his daughter's childhood.",
 "Dust is ruining the crops, and books keep falling from one bedroom shelf.",
 "An hour on one planet is worth years at home, and the messages pile up.",
 "{D} asked a physicist to help draw the black hole in this {Y} film.",
 "{A1} pilots the Endurance with {A2}."],
 ["The way out lies near Saturn.", "Their robots look like walking slabs.", "A wristwatch matters a great deal.", "The score leans on a church organ.", "His daughter is called Murph."])
F("Avatar", 2009, [
 "A man takes over his twin brother's job, because only his body fits the equipment.",
 "Sent to win over the locals for a mining company, he falls for their way of life instead.",
 "He runs, flies and falls in love in a tall blue body while his own lies asleep.",
 "{D} spent years on its technology before it became {Y}'s giant hit.",
 "{A1} is Jake Sully and {A2} is Neytiri."],
 ["The mineral has a joking name.", "The hero uses a wheelchair.", "The moon is called Pandora.", "Hair braids connect people to animals.", "The people are the Na'vi."], series="Avatar")
F("Toy Story", 1995, [
 "A long-time favourite is replaced on a birthday by someone who has no idea what he really is.",
 "The rivals are lost at a petrol station and must get home before moving day.",
 "Everyone freezes when a person walks in, including the soldiers and the dinosaur.",
 "{D} made it the first feature animated entirely by computer, in {Y}.",
 "{A1} voices Woody and {A2} voices Buzz Lightyear."],
 ["The boy next door is cruel to his things.", "A claw machine is worshipped.", "A name is written on a boot.", "A rocket finishes the chase.", "The boy is called Andy."], series="Toy Story")
F("Finding Nemo", 2003, [
 "An overprotective single parent crosses half an ocean because of one act of defiance on the first day of school.",
 "His only companion means well but forgets everything within minutes.",
 "Sharks hold a support group, turtles ride a current, and an escape is planned from a dentist's tank.",
 "{D} set it on the Great Barrier Reef for this {Y} animation.",
 "{A1} voices the clownfish father; {A2} voices Dory."],
 ["One fin is smaller than the other.", "The address is in Sydney.", "The gulls know only one word.", "Someone claims to speak whale.", "The advice is to just keep swimming."], series="Finding")
F("The Lion King", 1994, [
 "A prince runs from home believing he caused his father's death, and learns to stop worrying instead.",
 "His uncle has the throne, the land is dying, and an old friend finds him by accident.",
 "A warthog and a meerkat raise him on grubs and a two-word philosophy.",
 "Elton John's songs and Hans Zimmer's score drove this {Y} animation.",
 "{A1} voices the grown Simba, with James Earl Jones as Mufasa."],
 ["A stampede changes everything.", "Hyenas do the dirty work.", "A baboon keeps the royal records.", "The home is Pride Rock.", "The motto is hakuna matata."])
F("Forrest Gump", 1994, [
 "Someone on a bench tells strangers his life story, never noticing how much history he bumped into.",
 "He plays football, goes to war, meets presidents, and keeps writing to the same girl.",
 "He runs across the country for years because he felt like it, and buys a shrimping boat to keep a promise.",
 "{D} slipped his star into real newsreel footage in {Y}.",
 "{A1} compares life to a box of chocolates."],
 ["He wore leg braces as a boy.", "Table tennis takes him to China.", "He invests in a fruit company.", "The platoon leader is Lieutenant Dan.", "The girl is Jenny."])
F("The Shawshank Redemption", 1994, [
 "A quiet banker is good with rocks, tax returns and patience, in a place where only patience counts.",
 "He befriends the man who can get things, and spends years writing letters for a better library.",
 "A poster on a wall, a corrupt warden and a storm finally come together.",
 "{D} adapted it from a Stephen King novella in {Y}.",
 "{A1} is Andy; {A2} narrates as Red."],
 ["He asks for a small rock hammer.", "Cold beer is earned on a roof.", "Opera plays over the loudspeakers.", "The dream is a beach in Mexico.", "The setting is a prison in Maine."])
F("Pulp Fiction", 1994, [
 "Two colleagues chat about burgers abroad on their way to a very unpleasant appointment.",
 "A boxer, a gangster's wife and a pair of diner robbers share one city and a scrambled clock.",
 "There's a briefcase that glows, a gold watch with a history, and a dance contest.",
 "{D} won the top prize at Cannes with it in {Y}.",
 "{A1} and {A2} play the hitmen Vincent and Jules."],
 ["A milkshake costs five dollars.", "Someone called the Wolf cleans up.", "A Bible passage is quoted from memory.", "The restaurant staff dress as film stars.", "The story is told out of order."])
F("Fight Club", 1999, [
 "An insomniac attends support groups for illnesses he doesn't have, just to feel something.",
 "He meets a soap salesman on a flight, and his perfect flat blows up.",
 "Men meet in a basement under strict rules, the first of which is about not talking.",
 "{D} adapted Chuck Palahniuk's novel in {Y}.",
 "{A1} narrates; {A2} is Tyler Durden."],
 ["He owns a lot of catalogue furniture.", "The soap has a grim ingredient.", "Marla also fakes her way into the groups.", "The basement grows into Project Mayhem.", "The narrator is never named."])
F("Gladiator", 2000, [
 "A general wants only to go home for the harvest, but a dying ruler has other plans for him.",
 "Betrayed and sold, he becomes famous in the one place where his enemy must watch.",
 "He brushes his hand through wheat, rubs earth between his palms, and asks a crowd if it is entertained.",
 "{D} rebuilt part of the Colosseum for this {Y} epic.",
 "{A1} is Maximus; {A2} is the emperor Commodus."],
 ["The opening battle is in Germania.", "His nickname is the Spaniard.", "Tigers come up through trapdoors.", "The owner who trains him was once a fighter too.", "The new emperor killed his own father."], series="Gladiator")
F("Back to the Future", 1985, [
 "A teenager accidentally gets between his own parents on the day they were meant to fall in love.",
 "To fix it he needs a school dance, a bully and a very punctual bolt of lightning.",
 "The machine is a sports car that must hit eighty-eight miles an hour.",
 "{D} made it in {Y}, with Steven Spielberg among the producers.",
 "{A1} is Marty McFly and {A2} is Doc Brown."],
 ["A family photo keeps fading.", "The town clock has stopped.", "A skateboard is improvised from a scooter.", "The dance is called Enchantment Under the Sea.", "The car is a DeLorean."], series="Back to the Future")
F("The Silence of the Lambs", 1991, [
 "A trainee is sent to interview someone brilliant, and he insists on trading secrets for help.",
 "Another man is holding a senator's daughter, and the clock is running.",
 "Moths, a pit in a basement and night-vision goggles lead to the last few minutes.",
 "{D}'s {Y} thriller won all five of the major Oscars.",
 "{A1} is Clarice Starling; {A2} is Hannibal Lecter."],
 ["She once ran away from a ranch.", "He is moved in a mask and straps.", "The wanted man is known as Buffalo Bill.", "The conversations happen through glass.", "He mentions a nice Chianti."], series="Hannibal")
F("Get Out", 2017, [
 "A photographer spends a weekend with his girlfriend's parents, and everyone is slightly too friendly.",
 "The staff behave oddly, and one party guest panics at a camera flash.",
 "A teacup, a spoon and a leather armchair send him somewhere he can't move.",
 "{D} won the screenplay Oscar for this {Y} debut.",
 "{A1} plays Chris, opposite {A2} as Rose."],
 ["They hit a deer on the drive.", "The mother is a hypnotist.", "His best friend works in airport security.", "Cotton turns out to be useful.", "He falls into the Sunken Place."])
F("Parasite", 2019, [
 "A clever forged certificate gets a young man a tutoring job, and he starts thinking about openings for the family.",
 "One by one they become the staff of a house whose owners never suspect they're related.",
 "A stormy night, a doorbell and a hidden door turn the scheme upside down.",
 "{D} made it the first film not in English to win Best Picture.",
 "{A1} plays the father of the Kims, employed by the Parks."],
 ["They fold pizza boxes for money.", "A decorative rock is a gift.", "Peaches are used as a weapon.", "A lamp flickers in Morse code.", "The poor family lives half underground."], aliases=["Gisaengchung"])
F("Spirited Away", 2001, [
 "A sulky girl on moving day follows her parents through a tunnel, and they eat something they shouldn't.",
 "To get them back she must sign away part of her name and find a job.",
 "The workplace is a bathhouse whose guests include a river, a radish and a silent figure in a mask.",
 "{D}'s {Y} fantasy won the Oscar for animated feature.",
 "Her employer, the witch Yubaba, calls the heroine Sen."],
 ["Her parents are turned into pigs.", "Soot sprites carry the coal.", "A train runs over the water.", "The boy who helps her is Haku.", "It comes from Studio Ghibli."], aliases=["Sen to Chihiro no Kamikakushi"])
F("Coco", 2017, [
 "A boy hides a homemade guitar from a family that has banned music for generations.",
 "One borrowed instrument later, he's meeting relatives he knows only from photographs.",
 "He has until sunrise, a trail of marigold petals, and a trickster who is being forgotten.",
 "{D} set this {Y} Pixar film on the Day of the Dead.",
 "{A1} voices Miguel, who is guided by a skeleton called Héctor."],
 ["The family makes shoes.", "A torn picture hides a face.", "The dog is hairless and called Dante.", "Skeletons need a photo to cross over.", "The famous singer is Ernesto de la Cruz."])
F("Inside Out", 2015, [
 "The main characters all share one workplace, and they're fighting over the controls of someone's day.",
 "A move to San Francisco goes badly, and two of the crew are lost far from headquarters.",
 "Coloured glass spheres, a train of thought and a forgotten imaginary friend stand between them and home.",
 "{D} directed it for Pixar in {Y}.",
 "{A1} voices Joy, sharing a girl called Riley with Sadness, Anger, Fear and Disgust."],
 ["The girl plays ice hockey.", "Pizza is ruined with broccoli.", "Personality is built as islands.", "The imaginary friend is Bing Bong.", "Blue turns out to be needed."], series="Inside Out")
F("Mad Max: Fury Road", 2015, [
 "A driver takes a sudden turn off her route, and an entire army sets out to bring back what she's hiding.",
 "Her reluctant passenger started the day strapped to the front of somebody else's car.",
 "It's one long chase through a desert, out and back, with a guitarist who breathes fire.",
 "{D} returned to his own series after thirty years with this {Y} film.",
 "{A1} is Max and {A2} is Furiosa."],
 ["Milk and water are both hoarded.", "Pale boys spray their mouths with chrome.", "She has a mechanical arm.", "She's looking for the Green Place.", "The tyrant is Immortan Joe."], aliases=["Fury Road"], series="Mad Max")
F("The Social Network", 2010, [
 "A break-up at a noisy bar leads to a cruel website before the night is over.",
 "The founder is sued twice at once: by twins who rowed, and by his only friend.",
 "Its tale of a campus idea worth billions is told across two conference tables.",
 "{D} directed Aaron Sorkin's rapid-fire script in {Y}.",
 "{A1} plays Mark Zuckerberg, with {A2} as Eduardo."],
 ["It starts in a Harvard dormitory.", "An algorithm is written on a window.", "A chicken causes a scandal.", "The Napster founder suggests dropping a word.", "The company began with The in its name."])
F("La La Land", 2016, [
 "Two people keep meeting badly before they meet well: in traffic, over a piano, beside a pool.",
 "She's tired of auditions; he wants to save a kind of music by opening his own club.",
 "They dance at sunset above the lights and float into the stars at an observatory.",
 "{D} became the youngest winner of the directing Oscar with this {Y} musical.",
 "{A1} is Seb and {A2} is Mia."],
 ["It opens on a jammed motorway.", "The chapters are seasons.", "She works in a studio café.", "He joins a band he doesn't like.", "It was named Best Picture by mistake."])
F("Whiplash", 2014, [
 "A first-year student is picked by the teacher everyone fears, and soon wonders if that's lucky.",
 "He gives up his girlfriend, his sleep and some blood for a seat in the band.",
 "The question is always the same: was he rushing, or was he dragging?",
 "{D} was twenty-nine when it came out in {Y}.",
 "{A1} is the drummer; {A2} won an Oscar as Fletcher."],
 ["A chair is thrown.", "It's set at a music school in New York.", "A folder of sheet music goes missing.", "He practises until his hands bleed.", "The last number is Caravan."])
F("Everything Everywhere All at Once", 2022, [
 "A tax appointment about a failing laundrette turns out to be the least of a family's problems.",
 "A mother learns she's living the least successful version of herself, which makes her useful.",
 "Doing something absurd unlocks skills from other lives, including one with hot-dog fingers.",
 "Two directors both named Daniel won seven Oscars with this {Y} film.",
 "{A1} stars as Evelyn, with {A3} as her gentle husband."],
 ["Googly eyes get stuck to a computer.", "A bagel threatens existence.", "In one life they're two rocks.", "A raccoon is hidden under a chef's hat.", "The auditor is Jamie Lee Curtis."], aliases=["EEAAO"])
F("Oppenheimer", 2023, [
 "A theorist who was hopeless in the lab is asked to run the biggest one ever built.",
 "Years later a small room picks over his friendships, while another man's hearing unfolds in black and white.",
 "A town rises in the New Mexico desert, and everyone waits for one early-morning test.",
 "{D} released it in {Y}, on the same day as a very pink rival.",
 "{A1} plays the physicist; {A2} plays his wife Kitty."],
 ["An apple is poisoned early on.", "Marbles in a bowl measure progress.", "He talks with Einstein by a pond.", "The site is Los Alamos.", "Robert Downey Jr. plays Strauss."])
