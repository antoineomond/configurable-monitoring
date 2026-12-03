# Software
## Setup
- `git submodules update --init`

## LoRa receiver on Pi Zero W
### Compilation and deployment on the Pi Zero
On the Pi Zero (tested on Raspbian Bookworm), assuming the repo has been cloned there and cmake is installed:
- `sudo raspi-config nonint do_spi 0`
- `cd rpi_receiver && mkdir -p build && cd build && cmake .. && make -j`
- `./lora_spi_receiver`

### Push to remote server
`stdbuf -oL -eL ./rpi_receiver/build/lora_spi_receiver | ./ship-lines.sh <server> /var/log/samples.log`

Use stdbuf -oL -eL to prevent the process from retaining its output when piped to the `ship-lines.sh` script.

## LoRa transmitter on Pico 2
### Install picotool
The picotool version should be 2.3.0 as specified by the 2.2.0 version of the pico-sdk. Install latest 2.3.0 version: `https://github.com/raspberrypi/pico-sdk-tools/releases/download/v2.3.0-1/picotool-2.3.0-x86_64-lin.tar.gz` (if on another platform than Linux choose the corresponding binary). Then add the `picotool` folder from the extracted tar to your PATH.

### Compile and flash
On the host, assuming cmake is installed:
- `cd pico_transmitter && mkdir -p build && cd build`
- `cmake .. -DPICO_SDK_PATH=../../external/pico-sdk && make -j4`

Get the serial number of the connected Pico 2 in bootsel (idSerial):
- `sudo lsusb -v | grep -A12 -E "Pico|RP2350"`
- `export SERIAL_NUMBER=<idSerial>`

Flash (replace picotool by where you installed it on the machine):
- `sudo <picotool_path>/picotool load --ser $SERIAL_NUMBER -f -x lora_spi_transmitter.uf2`

### CSV format
`temperature,humidity,pressure,gas,sample,len,rssi,snr`

## Data visualisation on the remote server
Copy `app.R` on the remote server. On the remote server, install R. Install the R packages shiny and ggplot2. Launch the server like this: `CSV_FILE=/var/log/samples.log Rscript -e 'shiny::runApp("app.R", host="0.0.0.0", port=8080)'`

# Hardware
- Radio: SX1262
- Receiver: Pi Zero W (connected to an SX1262)
- Sender: Pico 2 (connected to another SX1262)
- Sensor: Adafruit BME680

## Reading results
- The temperature is shown in Celsius. Check with the room temperature
- The humidity is shown as percentage. Blow on the sensor to check if humidity has a bump
- The pressure is shown in hectopascal. Get the atmospheric pressure of your city to check the result
- The gas sensor shows the resistance in Ohm and takes 30 minutes to stabilize (https://learn.adafruit.com/adafruit-bme680-humidity-temperature-barometic-pressure-voc-gas?view=all). Higher concentrations of VOC will make the resistance lower.

