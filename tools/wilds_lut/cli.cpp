#include "wilds_lut.hpp"

#include <chrono>
#include <fstream>
#include <iostream>
#include <iterator>
#include <stdexcept>
#include <string>

namespace {

wilds_lut::Bytes read(const char *path)
{
    std::ifstream file(path, std::ios::binary);
    if (!file)
        throw std::runtime_error(std::string("Cannot open ") + path);
    return {std::istreambuf_iterator<char>(file), {}};
}

} // namespace

int main(int argc, char **argv)
{
    try {
        if (argc != 5 && argc != 6) {
            std::cerr << "usage: wilds_lut_cli MODEL NEUTRAL CUBE OUTPUT [--cancel-test]\n";
            return 2;
        }
        const bool cancel_test = argc == 6;
        if (cancel_test && std::string(argv[5]) != "--cancel-test")
            return 2;
        const auto model = wilds_lut::read_model(read(argv[1]));
        const auto neutral = read(argv[2]);
        const auto input = read(argv[3]);
        const auto start = std::chrono::steady_clock::now();
        std::size_t last = 0;
        const auto progress = [&](const wilds_lut::Progress &p) {
            if (p.done > p.total || (p.phase == wilds_lut::Phase::convert && p.done < last))
                throw std::runtime_error("Invalid progress event.");
            if (p.phase == wilds_lut::Phase::convert)
                last = p.done;
            return !cancel_test || p.phase != wilds_lut::Phase::convert || p.done < 64;
        };
        const auto result = wilds_lut::convert(std::string(input.begin(), input.end()), neutral, model, progress);
        if (cancel_test) {
            if (result.status != wilds_lut::Status::cancelled || !result.payload.empty() || last < 64)
                throw std::runtime_error("Cancellation did not stop conversion.");
            return 0;
        }
        if (result.status != wilds_lut::Status::complete || last != 35937)
            throw std::runtime_error("Incomplete conversion.");
        std::ofstream output(argv[4], std::ios::binary);
        output.write(reinterpret_cast<const char *>(result.payload.data()), result.payload.size());
        output.close();
        if (!output)
            throw std::runtime_error("Failed to write payload.");
        std::cout << std::chrono::duration<double>(std::chrono::steady_clock::now()-start).count() << '\n';
        return 0;
    } catch (const std::exception &error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
