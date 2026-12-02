#include <emscripten/bind.h>
#include "ui/ui.h"

#include <cstdio>
#include <set>
#include <sstream>

namespace bwgame::ui {
void log_str(a_string message) { std::fputs(message.c_str(), stderr); }
void fatal_error_str(a_string message) { throw exception(message); }
}

namespace native_window {
struct window_impl {};
window::window() = default;
window::~window() = default;
bool window::get_key_state(int) { return false; }
void window::get_cursor_pos(int* x, int* y) { *x = *y = -1; }
}

namespace native_window_drawing {
struct browser_palette : palette {
    void set_colors(color[256]) override {}
};
palette* new_palette() { return new browser_palette; }
void delete_palette(palette* value) { delete value; }
std::unique_ptr<surface> load_image(const void*, size_t) { return {}; }
}

// The native portrait and cinematic paths are unused by the web HUD.
extern "C" {
smk smk_open_memory(const unsigned char*, unsigned long) { return nullptr; }
void smk_close(smk) {}
char smk_info_all(smk, unsigned long*, unsigned long*, double*) { return -1; }
char smk_info_video(smk, unsigned long*, unsigned long*, unsigned char*) { return -1; }
char smk_enable_video(smk, unsigned char) { return -1; }
char smk_first(smk) { return -1; }
}

namespace native_sound {
int frequency;
int channels;

struct wave : sound {
    std::vector<uint8_t> bytes;
};

void init() {}
std::unique_ptr<sound> load_wav(const void* data, size_t size) {
    auto result = std::make_unique<wave>();
    auto first = static_cast<const uint8_t*>(data);
    result->bytes.assign(first, first + size);
    return result;
}
void play(int channel, sound* value, int volume, int pan) {
    const auto& bytes = static_cast<wave*>(value)->bytes;
    emscripten::val::module_property("playSound")(
        channel, emscripten::val(emscripten::typed_memory_view(bytes.size(), bytes.data())), volume, pan);
}
bool is_playing(int channel) { return emscripten::val::module_property("isSoundPlaying")(channel).as<bool>(); }
void stop(int channel) { emscripten::val::module_property("stopSound")(channel); }
void set_volume(int, int) {}
}

namespace {
using namespace bwgame;
using emscripten::val;

struct Match : ui_functions {
    Match(game_player player) : ui_functions(std::move(player)) {
        create_window = draw_ui_elements = false;
        ui_legacy = true;
        game_input = true;
        world_scale = 1;
        view_scale = fp16::integer(1);
    }

    int opponent = -1;
    bool rejected = false;
    std::vector<uint8_t> pixels;
    std::vector<uint32_t> frame;
    std::vector<uint8_t> minimap;
    std::vector<uint32_t> minimap_frame;

    void resize(int width, int height) {
        screen_width = view_width = std::clamp(width, 1, 1440);
        screen_height = view_height = std::clamp(height, 1, 900);
        pixels.resize(screen_width * screen_height);
        frame.resize(pixels.size());
        pan(0, 0);
    }

    void pan(int dx, int dy) {
        screen_pos.x = std::clamp(screen_pos.x + dx, 0, std::max(0, int(game_st.map_width) - int(view_width)));
        screen_pos.y = std::clamp(screen_pos.y + dy, 0, std::max(0, int(game_st.map_height) - int(view_height)));
    }

    void center(int x, int y) {
        screen_pos = {x - int(view_width / 2), y - int(view_height / 2)};
        pan(0, 0);
    }

    static uint32_t rgba(uint32_t rgb) {
        return 0xff000000u | ((rgb & 0xff) << 16) | (rgb & 0xff00) | ((rgb >> 16) & 0xff);
    }

    val render() {
        current_selection.erase(std::remove_if(current_selection.begin(), current_selection.end(), [&](unit_id id) {
            const auto* unit = get_unit(id);
            return !unit || !unit->sprite;
        }), current_selection.end());
        std::fill(pixels.begin(), pixels.end(), 0);
        draw_tiles(pixels.data(), screen_width);
        if (space_map()) draw_parallax_sd(pixels.data(), screen_width);
        draw_sprites(pixels.data(), screen_width);
        for (size_t i = 0; i < pixels.size(); ++i) frame[i] = game_palette[pixels[i]];
        draw_fog(frame.data(), screen_width);
        draw_placement_overlay(frame.data(), screen_width);
        for (auto& pixel : frame) pixel = rgba(pixel);
        return val(emscripten::typed_memory_view(frame.size(), frame.data()));
    }

    val render_minimap() {
        int w = game_st.map_tile_width;
        int h = game_st.map_tile_height;
        int pitch = w + 2;
        // OpenBW's minimap renderer draws its outline and unit markers into
        // the margin beyond the map's last row.
        minimap.assign(pitch * (h + 10), 0);
        minimap_frame.resize(w * h);
        draw_minimap_into(minimap.data(), pitch, {{1, 1}, {w + 1, h + 1}});
        for (int y = 0; y < h; ++y) {
            for (int x = 0; x < w; ++x) {
                minimap_frame[y * w + x] = rgba(game_palette[minimap[(y + 1) * pitch + x + 1]]);
            }
        }
        return val(emscripten::typed_memory_view(minimap_frame.size(), minimap_frame.data()));
    }

    void order(Orders type, xy pos, unit_t* target, bool contextual = false) {
        if (!submit_select_action()) return;
        auto target_id = target ? get_unit_id(target).raw_value : 0;
        game_action_writer action;
        action.u8(contextual ? 20 : 21);
        action.i16(pos.x);
        action.i16(pos.y);
        action.u16(target_id);
        action.u16(int(UnitTypes::None));
        if (!contextual) action.u8(int(type));
        action.u8(0);
        submit_game_action(action);
        if (!rejected) play_unit_yes(first_own_selected_unit());
    }

    void preview(int x, int y) {
        if (!placing_type) return;
        xy pos = screen_to_world(x, y);
        if (is_gas_building(placing_type)) pos = snap_gas_placement(pos);
        auto half = placing_type->placement_size / 2;
        placing_pos = {std::max(0, pos.x - half.x) / 32 * 32 + half.x,
                       std::max(0, pos.y - half.y) / 32 * 32 + half.y};
    }

    std::string tap(int x, int y, bool same_type, bool command) {
        rejected = false;
        auto pos = screen_to_world(x, y);
        if (!is_in_bounds(pos, {{0, 0}, {int(game_st.map_width), int(game_st.map_height)}})) return "";
        auto* target = select_get_unit_at(pos);
        if (target && !(target->sprite->visibility_flags & (1 << game_local_player))) target = nullptr;
        if (placing_type) {
            preview(x, y);
            return "";
        }
        if (attack_armed || ability_armed_order >= 0) {
            Orders type = attack_armed ? (target ? Orders::AttackUnit : Orders::AttackMove) : Orders(ability_armed_order);
            if (type == Orders::RallyPointTile && target) type = Orders::RallyPointUnit;
            attack_armed = false;
            ability_armed_order = -1;
            order(type, pos, target);
        } else if (auto* own = first_own_selected_unit(); own && (command || !target || target->owner != game_local_player)) {
            if (ut_building(own) && !u_flying(own)) {
                order(target ? Orders::RallyPointUnit : Orders::RallyPointTile, pos, target);
            } else {
                order(Orders::Nothing, pos, target, true);
            }
        } else if (!command) {
            current_selection_clear();
            if (target) {
                current_selection_add(target);
                if (same_type && target->owner == game_local_player && unit_can_be_multi_selected(target)) {
                    for (auto* unit : find_units({screen_pos, screen_pos + xy(view_width, view_height)})) {
                        if (unit->owner == target->owner && unit->unit_type == target->unit_type && unit_can_be_selected(unit)) {
                            current_selection_add(unit);
                        }
                    }
                }
                play_unit_what(first_own_selected_unit());
            }
        }
        return rejected ? "That order is unavailable." : "";
    }

    void select_box(int x1, int y1, int x2, int y2) {
        current_selection_clear();
        rect area{screen_to_world(std::min(x1, x2), std::min(y1, y2)),
                  screen_to_world(std::max(x1, x2) + 1, std::max(y1, y2) + 1)};
        unit_t* building = nullptr;
        for (auto* unit : find_units(area)) {
            if (unit->owner != game_local_player || !unit_can_be_selected(unit)) continue;
            if (unit_can_be_multi_selected(unit)) current_selection_add(unit);
            else if (!building) building = unit;
        }
        if (current_selection.empty() && building) current_selection_add(building);
        play_unit_what(first_own_selected_unit());
    }

    std::string activate(int index) {
        if (index == -1 && placing_type) {
            if (placing_pos.x < 0) return "Tap the battlefield to choose a site.";
            const xy point = placing_pos - screen_pos;
            return place_building_at(point.x, point.y) ? "" : "Cannot build there.";
        }
        static_vector<card_button_t, 9> buttons;
        card_buttons(buttons);
        if (index < 0 || size_t(index) >= buttons.size()) return "";
        const auto& button = buttons[index];
        if (button.action == cardact_none) return "";
        if (!button.available) return "Requires more technology.";
        rejected = false;
        last_hud_msg.clear();
        card_activate(index);
        if (!last_hud_msg.empty()) return std::string(last_hud_msg.c_str());
        return rejected ? "That command is unavailable." : "";
    }
};

data_loading::data_files_loader<> archives;
std::unique_ptr<Match> match;

std::string init(const val& paths) {
    try {
        for (unsigned i = 0; i < paths["length"].as<unsigned>(); ++i) {
            archives.add_mpq_file(paths[i].as<std::string>().c_str());
        }
        return "";
    } catch (const std::exception& error) {
        return error.what();
    }
}

val archive_maps() {
    std::set<std::string> maps;
    // Retail CD MPQs can lack a listfile. Try the standard melee paths
    // documented by the engine's launcher and include only existing files.
    for (const auto* path : {
        "multimaps/(2)Challenger.scm",
        "multimaps/(2)River Crossing.scm",
        "multimaps/(4)Blood Bath.scm",
        "multimaps/(8)The Hunters.scm",
        "multimaps/broodwar/(2)Astral Balance.scm",
        "multimaps/broodwar/(2)Crystallis.scm",
        "multimaps/broodwar/(4)Eye of the Storm.scx",
        "multimaps/broodwar/(4)Nightfall.scx",
    }) {
        if (archives.file_exists(path)) maps.insert(path);
    }
    for (auto& archive : archives.mpqs) {
        if (!archive.mpq.file_exists("(listfile)")) continue;
        a_vector<uint8_t> list;
        archive(list, "(listfile)");
        std::istringstream input(std::string(list.begin(), list.end()));
        for (std::string path; std::getline(input, path);) {
            if (!path.empty() && path.back() == '\r') path.pop_back();
            std::replace(path.begin(), path.end(), '\\', '/');
            auto lower = path;
            for (char& c : lower) c = std::tolower(static_cast<unsigned char>(c));
            if (lower.size() < 4) continue;
            auto extension = lower.substr(lower.size() - 4);
            if (extension != ".scm" && extension != ".scx") continue;
            const auto base = lower.find('/');
            if (base == std::string::npos || (lower.substr(0, base) != "maps" && lower.substr(0, base) != "multimaps")) continue;
            const auto end = lower.find('/', base + 1);
            const auto category = lower.substr(base + 1, end == std::string::npos ? end : end - base - 1);
            if (category == "campaign" || category == "scenario" || category == "ums") continue;
            if (archive.mpq.file_exists(a_string(path.c_str()))) maps.insert(path);
        }
    }
    val result = val::array();
    for (const auto& path : maps) result.call<void>("push", path);
    return result;
}

std::string start(const std::string& path, bool bundled, int local_race, int enemy_race,
                  uint32_t seed, int width, int height) {
    try {
        match.reset();
        auto load = [](a_vector<uint8_t>& data, a_string name) { archives(data, std::move(name)); };
        match = std::make_unique<Match>(game_player(load));
        auto& game = *match;
        game.load_data_file = load;
        game.data_file_exists = [](const a_string& name) { return archives.file_exists(name); };
        game.init();
        game.load_unit_names();
        game_load_functions loader(game.st);
        const auto setup = [&] {
            std::vector<int> slots;
            for (int i = 0; i < 8; ++i) {
                auto& player = game.st.players[i];
                if (player.controller == player_t::controller_open || player.controller == player_t::controller_computer) {
                    slots.push_back(i);
                    player.controller = player_t::controller_closed;
                }
            }
            if (slots.size() < 2) error("Choose a map with at least two players.");
            game.game_local_player = slots[0];
            game.opponent = slots[1];
            auto& human = game.st.players[slots[0]];
            auto& enemy = game.st.players[slots[1]];
            human.controller = player_t::controller_occupied;
            enemy.controller = player_t::controller_occupied;
            human.race = race_t(local_race);
            enemy.race = race_t(enemy_race);
            game.st.lcg_rand_state = seed;
            loader.setup_info.victory_condition = 1;
            loader.setup_info.starting_units = 1;
            loader.setup_info.resource_type = 1;
        };
        if (bundled) {
            a_vector<uint8_t> data;
            archives(data, path.c_str());
            data_loading::mpq_data map(data.data(), data.size());
            loader.load_map(map, setup);
        } else {
            loader.load_map_file(path.c_str(), setup);
        }

        game.st.players[game.opponent].controller = player_t::controller_computer_game;
        const char race = "ZTP"[enemy_race];
        const uint32_t script = race | ('M' << 8) | ('C' << 16) | ('u' << 24);
        if (!game.ai_start_script(game.opponent, script)) error("Melee AI script missing from the MPQ archives.");
        game.game_action_submit = [&game](const uint8_t* data, size_t size) {
            if (!game.read_action(game.game_local_player, data, size) && data[0] != 9) game.rejected = true;
        };
        game.set_image_data();
        game.resize(width, height);
        const auto base = game.game_st.start_locations[game.game_local_player];
        game.center(base.x, base.y);
        return "";
    } catch (const std::exception& error) {
        match.reset();
        return error.what();
    }
}

val snapshot() {
    auto& game = *match;
    const auto player = game.game_local_player;
    const int race = int(game.st.players[player].race);
    val result = val::object();
    result.set("minerals", game.st.current_minerals[player]);
    result.set("gas", game.st.current_gas[player]);
    result.set("supply", game.st.supply_used[player][race].raw_value / 2.0);
    result.set("capacity", std::min(200.0, game.st.supply_available[player][race].raw_value / 2.0));
    result.set("mapWidth", game.game_st.map_tile_width);
    result.set("mapHeight", game.game_st.map_tile_height);
    const auto selected = game.current_selection.empty() ? nullptr : game.get_unit(game.current_selection.front());
    result.set("selected", selected ? std::string(game.unit_name(selected->unit_type).c_str()) : "");
    result.set("selectionCount", game.current_selection.size());
    result.set("placing", game.placing_type ? std::string(game.unit_name(game.placing_type).c_str()) : "");
    result.set("armed", game.attack_armed || game.ability_armed_order >= 0);
    if (selected && !selected->build_queue.empty()) {
        const auto type = selected->build_queue.front();
        const unit_t* building = game.ut_building(selected) ? selected->current_build_unit : nullptr;
        const int remaining = building ? building->remaining_build_time : selected->remaining_build_time;
        result.set("production", std::string(game.unit_name(type).c_str()));
        result.set("remaining", remaining);
        result.set("buildTime", type->build_time);
        result.set("queued", selected->build_queue.size());
    } else if (selected && !game.u_completed(selected)) {
        result.set("production", std::string(game.unit_name(selected->unit_type).c_str()));
        result.set("remaining", selected->remaining_build_time);
        result.set("buildTime", selected->unit_type->build_time);
        result.set("queued", 1);
    }

    val card = val::array();
    static_vector<ui_functions::card_button_t, 9> buttons;
    game.card_buttons(buttons);
    for (unsigned i = 0; i < buttons.size(); ++i) {
        const auto& button = buttons[i];
        if (button.action == ui_functions::cardact_none) continue;
        val item = val::object();
        item.set("slot", i);
        auto label = std::string(button.label ? button.label : "");
        switch (button.action) {
        case ui_functions::cardact_build:
        case ui_functions::cardact_train:
        case ui_functions::cardact_morph:
        case ui_functions::cardact_morph_building:
        case ui_functions::cardact_addon: {
            auto type = game.get_unit_type(UnitTypes(button.arg));
            auto name = game.unit_name(type);
            if (!name.empty()) label = name.c_str();
            item.set("minerals", type->mineral_cost);
            item.set("gas", type->gas_cost);
            break;
        }
        case ui_functions::cardact_attack:
            label = "Attack-Move";
            break;
        default:
            break;
        }
        item.set("label", label);
        item.set("available", button.available);
        card.call<void>("push", item);
    }
    result.set("card", card);
    if (game.player_defeated(player)) result.set("result", std::string("Defeat"));
    else if (game.player_won(player) || game.player_defeated(game.opponent)) result.set("result", std::string("Victory"));
    return result;
}
}

EMSCRIPTEN_BINDINGS(openbw_browser) {
    using emscripten::function;
    function("initArchives", &init);
    function("archiveMaps", &archive_maps);
    function("startMatch", &start);
    function("state", &snapshot);
    function("resize", +[](int w, int h) { match->resize(w, h); });
    function("pan", +[](int x, int y) { match->pan(x, y); });
    function("center", +[](int x, int y) { match->center(x, y); });
    function("render", +[] { return match->render(); });
    function("minimap", +[] { return match->render_minimap(); });
    function("tap", +[](int x, int y, bool same, bool command) { return match->tap(x, y, same, command); });
    function("preview", +[](int x, int y) { match->preview(x, y); });
    function("box", +[](int x1, int y1, int x2, int y2) { match->select_box(x1, y1, x2, y2); });
    function("activate", +[](int slot) { return match->activate(slot); });
    function("nextFrame", +[] {
        match->state_functions::next_frame();
        match->poll_last_error();
        auto notice = std::string(match->last_hud_msg.c_str());
        match->last_hud_msg.clear();
        return notice;
    });
    function("setMuted", +[](bool muted) { match->set_volume(muted ? 0 : 50); });
    function("endMatch", +[] { match.reset(); });
}
